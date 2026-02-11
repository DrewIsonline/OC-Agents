#!/usr/bin/env python3
"""
=============================================================================
Audit Logger
=============================================================================
Comprehensive audit logging for all agent actions and tool executions.
"""

import os
import json
import logging
from typing import Dict, Any, Optional
from datetime import datetime

import psycopg2
from psycopg2.extras import RealDictCursor, Json


logger = logging.getLogger(__name__)


class AuditLogger:
    """Audit logging for agent activities."""

    def __init__(self, db_conn=None):
        """Initialize audit logger with database connection."""
        self.db_conn = db_conn or self._create_connection()

    def _create_connection(self):
        """Create database connection."""
        return psycopg2.connect(
            dbname=os.getenv('POSTGRES_DB', 'openclaw'),
            user=os.getenv('POSTGRES_USER', 'openclaw'),
            password=os.getenv('POSTGRES_PASSWORD'),
            host=os.getenv('POSTGRES_HOST', 'postgres'),
            port=os.getenv('POSTGRES_PORT', '5432'),
            cursor_factory=RealDictCursor
        )

    def log(
        self,
        action: str,
        agent_id: Optional[str] = None,
        agent_name: Optional[str] = None,
        user_id: Optional[str] = None,
        resource_type: Optional[str] = None,
        resource_id: Optional[str] = None,
        details: Optional[Dict[str, Any]] = None,
        ip_address: Optional[str] = None,
        user_agent: Optional[str] = None,
        status: str = 'success',
        error_message: Optional[str] = None,
        execution_time_ms: Optional[int] = None
    ):
        """
        Log an audit event.

        Args:
            action: Action performed (e.g., 'agent.execute', 'skill.use', 'file.read')
            agent_id: UUID of the agent
            agent_name: Name of the agent
            user_id: User who initiated the action
            resource_type: Type of resource accessed
            resource_id: ID of the resource
            details: Additional details (JSON)
            ip_address: IP address of the request
            user_agent: User agent string
            status: 'success', 'failure', 'warning'
            error_message: Error message if status is failure
            execution_time_ms: Execution time in milliseconds
        """
        try:
            cursor = self.db_conn.cursor()

            cursor.execute("""
                INSERT INTO audit_logs (
                    agent_id, agent_name, user_id, action, resource_type,
                    resource_id, details, ip_address, user_agent, status,
                    error_message, execution_time_ms
                )
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                RETURNING id
            """, (
                agent_id, agent_name, user_id, action, resource_type,
                resource_id, Json(details or {}), ip_address, user_agent,
                status, error_message, execution_time_ms
            ))

            log_id = cursor.fetchone()['id']
            self.db_conn.commit()

            # Also log to file if enabled
            if os.getenv('AUDIT_LOG_ENABLED', 'true').lower() == 'true':
                self._log_to_file(
                    log_id, action, agent_name, user_id, resource_type,
                    details, status, error_message
                )

            return log_id

        except Exception as e:
            logger.error(f"Failed to write audit log: {e}")
            self.db_conn.rollback()
            return None

    def _log_to_file(
        self,
        log_id: str,
        action: str,
        agent_name: Optional[str],
        user_id: Optional[str],
        resource_type: Optional[str],
        details: Optional[Dict[str, Any]],
        status: str,
        error_message: Optional[str]
    ):
        """Write audit log to file."""
        log_file = os.getenv('AUDIT_LOG_PATH', '/var/log/openclaw/audit.log')

        try:
            os.makedirs(os.path.dirname(log_file), exist_ok=True)

            log_entry = {
                'timestamp': datetime.utcnow().isoformat(),
                'log_id': str(log_id),
                'action': action,
                'agent': agent_name,
                'user': user_id,
                'resource_type': resource_type,
                'status': status,
                'error': error_message,
                'details': details
            }

            with open(log_file, 'a') as f:
                f.write(json.dumps(log_entry) + '\n')

        except Exception as e:
            logger.error(f"Failed to write audit log to file: {e}")

    def log_tool_execution(
        self,
        agent_id: str,
        agent_name: str,
        tool_name: str,
        tool_args: Dict[str, Any],
        result: Optional[Dict[str, Any]] = None,
        status: str = 'success',
        error_message: Optional[str] = None,
        execution_time_ms: Optional[int] = None
    ):
        """Log tool execution."""
        return self.log(
            action='tool.execute',
            agent_id=agent_id,
            agent_name=agent_name,
            resource_type='tool',
            resource_id=tool_name,
            details={
                'tool_name': tool_name,
                'arguments': tool_args,
                'result': result
            },
            status=status,
            error_message=error_message,
            execution_time_ms=execution_time_ms
        )

    def log_file_access(
        self,
        agent_id: str,
        agent_name: str,
        file_path: str,
        operation: str,  # 'read', 'write', 'delete'
        status: str = 'success',
        error_message: Optional[str] = None
    ):
        """Log file access."""
        return self.log(
            action=f'file.{operation}',
            agent_id=agent_id,
            agent_name=agent_name,
            resource_type='file',
            resource_id=file_path,
            details={'file_path': file_path, 'operation': operation},
            status=status,
            error_message=error_message
        )

    def log_network_request(
        self,
        agent_id: str,
        agent_name: str,
        url: str,
        method: str,
        status_code: Optional[int] = None,
        status: str = 'success',
        error_message: Optional[str] = None,
        execution_time_ms: Optional[int] = None
    ):
        """Log network request."""
        return self.log(
            action='network.request',
            agent_id=agent_id,
            agent_name=agent_name,
            resource_type='url',
            resource_id=url,
            details={
                'url': url,
                'method': method,
                'status_code': status_code
            },
            status=status,
            error_message=error_message,
            execution_time_ms=execution_time_ms
        )

    def query_logs(
        self,
        agent_id: Optional[str] = None,
        user_id: Optional[str] = None,
        action: Optional[str] = None,
        status: Optional[str] = None,
        limit: int = 100
    ) -> list:
        """Query audit logs with filters."""
        cursor = self.db_conn.cursor()

        query = "SELECT * FROM audit_logs WHERE 1=1"
        params = []

        if agent_id:
            query += " AND agent_id = %s"
            params.append(agent_id)

        if user_id:
            query += " AND user_id = %s"
            params.append(user_id)

        if action:
            query += " AND action = %s"
            params.append(action)

        if status:
            query += " AND status = %s"
            params.append(status)

        query += " ORDER BY timestamp DESC LIMIT %s"
        params.append(limit)

        cursor.execute(query, params)
        return cursor.fetchall()

    def close(self):
        """Close database connection."""
        if self.db_conn:
            self.db_conn.close()


# Example usage
if __name__ == '__main__':
    # Demo: Log some sample events
    logger_instance = AuditLogger()

    # Log tool execution
    logger_instance.log_tool_execution(
        agent_id='agent-123',
        agent_name='research',
        tool_name='web_search',
        tool_args={'query': 'OpenAI GPT-4'},
        result={'results': ['...']},
        status='success',
        execution_time_ms=245
    )

    # Log file access
    logger_instance.log_file_access(
        agent_id='agent-123',
        agent_name='research',
        file_path='/workspace/report.txt',
        operation='write',
        status='success'
    )

    # Query logs
    recent_logs = logger_instance.query_logs(limit=10)
    for log in recent_logs:
        print(f"{log['timestamp']} - {log['action']} - {log['status']}")

    logger_instance.close()
