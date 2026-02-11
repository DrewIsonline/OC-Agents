#!/usr/bin/env python3
"""
=============================================================================
OpenClaw Agent Factory
=============================================================================
Loads agent configurations, enforces skill allowlists, and manages agent
lifecycle. This service runs continuously to process agent queue and
enforce security policies.
"""

import os
import sys
import json
import yaml
import time
import signal
import logging
import hashlib
from pathlib import Path
from typing import Dict, List, Optional, Any
from datetime import datetime

import psycopg2
from psycopg2.extras import RealDictCursor, Json
import redis

# Configure logging
logging.basicConfig(
    level=os.getenv('LOG_LEVEL', 'INFO').upper(),
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

# Configuration
AGENT_CONFIG_DIR = Path('/app/agents')
AGENT_WORKSPACE = os.getenv('AGENT_WORKSPACE', '/workspace')
MAX_CONCURRENT_AGENTS = int(os.getenv('MAX_CONCURRENT_AGENTS', '12'))
SKILL_ALLOWLIST_ENABLED = os.getenv('SKILL_ALLOWLIST_ENABLED', 'true').lower() == 'true'


class DatabaseConnection:
    """Manages PostgreSQL database connections."""

    def __init__(self):
        self.conn_params = {
            'dbname': os.getenv('POSTGRES_DB', 'openclaw'),
            'user': os.getenv('POSTGRES_USER', 'openclaw'),
            'password': os.getenv('POSTGRES_PASSWORD'),
            'host': os.getenv('POSTGRES_HOST', 'postgres'),
            'port': os.getenv('POSTGRES_PORT', '5432')
        }
        self.conn = None

    def connect(self):
        """Establish database connection."""
        try:
            self.conn = psycopg2.connect(**self.conn_params, cursor_factory=RealDictCursor)
            logger.info("Connected to PostgreSQL database")
        except Exception as e:
            logger.error(f"Failed to connect to database: {e}")
            raise

    def get_cursor(self):
        """Get a database cursor."""
        if not self.conn or self.conn.closed:
            self.connect()
        return self.conn.cursor()

    def commit(self):
        """Commit current transaction."""
        if self.conn:
            self.conn.commit()

    def close(self):
        """Close database connection."""
        if self.conn:
            self.conn.close()
            logger.info("Database connection closed")


class RedisConnection:
    """Manages Redis connections."""

    def __init__(self):
        redis_password = os.getenv('REDIS_PASSWORD')
        redis_host = os.getenv('REDIS_HOST', 'redis')
        redis_port = int(os.getenv('REDIS_PORT', '6379'))
        redis_db = int(os.getenv('REDIS_QUEUE_DB', '0'))

        self.client = redis.Redis(
            host=redis_host,
            port=redis_port,
            db=redis_db,
            password=redis_password,
            decode_responses=True
        )
        logger.info("Connected to Redis")

    def get_client(self):
        """Get Redis client."""
        return self.client


class SkillAllowlist:
    """Manages skill allowlist and security policies."""

    def __init__(self, db: DatabaseConnection):
        self.db = db

    def is_skill_allowed(self, skill_name: str) -> bool:
        """Check if a skill is in the allowlist and approved."""
        if not SKILL_ALLOWLIST_ENABLED:
            logger.warning("Skill allowlist is disabled - allowing all skills")
            return True

        cursor = self.db.get_cursor()
        cursor.execute(
            "SELECT status FROM skills WHERE name = %s",
            (skill_name,)
        )
        result = cursor.fetchone()

        if not result:
            logger.warning(f"Skill '{skill_name}' not found in allowlist")
            return False

        if result['status'] != 'approved':
            logger.warning(f"Skill '{skill_name}' is not approved (status: {result['status']})")
            return False

        return True

    def get_skill_permissions(self, skill_name: str) -> Dict[str, Any]:
        """Get permissions for a specific skill."""
        cursor = self.db.get_cursor()
        cursor.execute(
            "SELECT permissions FROM skills WHERE name = %s AND status = 'approved'",
            (skill_name,)
        )
        result = cursor.fetchone()

        if not result:
            return {}

        return result['permissions'] or {}

    def validate_skill_code(self, skill_name: str, code: str) -> bool:
        """Validate skill code against stored hash."""
        cursor = self.db.get_cursor()
        cursor.execute(
            "SELECT code_hash FROM skills WHERE name = %s",
            (skill_name,)
        )
        result = cursor.fetchone()

        if not result or not result['code_hash']:
            return False

        computed_hash = hashlib.sha256(code.encode()).hexdigest()
        return computed_hash == result['code_hash']


class AgentFactory:
    """Main agent factory class."""

    def __init__(self):
        self.db = DatabaseConnection()
        self.redis = RedisConnection()
        self.allowlist = SkillAllowlist(self.db)
        self.running = True
        self.active_agents = 0

        # Set up signal handlers
        signal.signal(signal.SIGINT, self._shutdown)
        signal.signal(signal.SIGTERM, self._shutdown)

    def _shutdown(self, signum, frame):
        """Graceful shutdown handler."""
        logger.info(f"Received signal {signum}, shutting down...")
        self.running = False

    def load_agent_configs(self) -> List[Dict[str, Any]]:
        """Load all agent configurations from YAML files."""
        configs = []

        if not AGENT_CONFIG_DIR.exists():
            logger.error(f"Agent config directory not found: {AGENT_CONFIG_DIR}")
            return configs

        for config_file in AGENT_CONFIG_DIR.glob('*.yaml'):
            try:
                with open(config_file, 'r') as f:
                    config = yaml.safe_load(f)
                    config['_source_file'] = config_file.name
                    configs.append(config)
                    logger.info(f"Loaded agent config: {config_file.name}")
            except Exception as e:
                logger.error(f"Failed to load {config_file}: {e}")

        return configs

    def validate_agent_config(self, config: Dict[str, Any]) -> bool:
        """Validate agent configuration."""
        required_fields = ['name', 'type', 'description', 'skills']

        for field in required_fields:
            if field not in config:
                logger.error(f"Agent config missing required field: {field}")
                return False

        # Validate skills against allowlist
        if SKILL_ALLOWLIST_ENABLED:
            for skill_name in config.get('skills', []):
                if not self.allowlist.is_skill_allowed(skill_name):
                    logger.error(f"Agent '{config['name']}' uses disallowed skill: {skill_name}")
                    return False

        return True

    def register_agent(self, config: Dict[str, Any]) -> Optional[str]:
        """Register an agent in the database."""
        try:
            cursor = self.db.get_cursor()

            # Check if agent already exists
            cursor.execute("SELECT id FROM agents WHERE name = %s", (config['name'],))
            existing = cursor.fetchone()

            if existing:
                # Update existing agent
                cursor.execute("""
                    UPDATE agents
                    SET type = %s,
                        description = %s,
                        config = %s,
                        updated_at = NOW()
                    WHERE name = %s
                    RETURNING id
                """, (
                    config['type'],
                    config['description'],
                    Json(config),
                    config['name']
                ))
                agent_id = cursor.fetchone()['id']
                logger.info(f"Updated agent: {config['name']} (ID: {agent_id})")
            else:
                # Insert new agent
                cursor.execute("""
                    INSERT INTO agents (name, type, description, config, status)
                    VALUES (%s, %s, %s, %s, 'active')
                    RETURNING id
                """, (
                    config['name'],
                    config['type'],
                    config['description'],
                    Json(config)
                ))
                agent_id = cursor.fetchone()['id']
                logger.info(f"Registered new agent: {config['name']} (ID: {agent_id})")

            # Register agent skills
            self._register_agent_skills(agent_id, config.get('skills', []))

            self.db.commit()
            return str(agent_id)

        except Exception as e:
            logger.error(f"Failed to register agent '{config['name']}': {e}")
            return None

    def _register_agent_skills(self, agent_id: str, skill_names: List[str]):
        """Register skills for an agent."""
        cursor = self.db.get_cursor()

        # Remove existing skills
        cursor.execute("DELETE FROM agent_skills WHERE agent_id = %s", (agent_id,))

        # Add new skills
        for skill_name in skill_names:
            cursor.execute("""
                INSERT INTO agent_skills (agent_id, skill_id, enabled)
                SELECT %s, id, true
                FROM skills
                WHERE name = %s AND status = 'approved'
            """, (agent_id, skill_name))

    def initialize_agents(self):
        """Initialize all agents from configuration files."""
        logger.info("Initializing agents...")

        self.db.connect()
        configs = self.load_agent_configs()

        registered_count = 0
        failed_count = 0

        for config in configs:
            if self.validate_agent_config(config):
                agent_id = self.register_agent(config)
                if agent_id:
                    registered_count += 1
                else:
                    failed_count += 1
            else:
                logger.error(f"Invalid agent config: {config.get('name', 'unknown')}")
                failed_count += 1

        logger.info(f"Agent initialization complete: {registered_count} registered, {failed_count} failed")

    def process_agent_queue(self):
        """Process agent execution queue (main loop)."""
        logger.info("Starting agent queue processor...")

        redis_client = self.redis.get_client()

        while self.running:
            try:
                # Check if we can process more agents
                if self.active_agents >= MAX_CONCURRENT_AGENTS:
                    time.sleep(1)
                    continue

                # Get next task from queue (blocking with timeout)
                task_data = redis_client.blpop('agent:queue', timeout=5)

                if not task_data:
                    continue

                _, task_json = task_data
                task = json.loads(task_json)

                logger.info(f"Processing task: {task.get('execution_id')}")

                # Process task in background
                # In production, this would spawn a worker or use a task queue
                self._process_task(task)

            except Exception as e:
                logger.error(f"Error processing queue: {e}")
                time.sleep(1)

        logger.info("Agent queue processor stopped")

    def _process_task(self, task: Dict[str, Any]):
        """Process a single agent task."""
        # This is a placeholder - actual implementation would:
        # 1. Validate task against agent permissions
        # 2. Create isolated workspace
        # 3. Execute agent with task
        # 4. Collect results and audit logs
        # 5. Clean up workspace
        logger.info(f"Task processed: {task.get('execution_id')}")

    def run(self):
        """Main entry point."""
        logger.info("OpenClaw Agent Factory starting...")

        try:
            self.initialize_agents()
            self.process_agent_queue()
        except Exception as e:
            logger.error(f"Fatal error: {e}")
            sys.exit(1)
        finally:
            self.db.close()
            logger.info("Agent Factory shutdown complete")


def main():
    """Main function."""
    import argparse

    parser = argparse.ArgumentParser(description='OpenClaw Agent Factory')
    parser.add_argument('--init', action='store_true', help='Initialize agents and exit')
    args = parser.parse_args()

    factory = AgentFactory()

    if args.init:
        factory.initialize_agents()
        factory.db.close()
        sys.exit(0)
    else:
        factory.run()


if __name__ == '__main__':
    main()
