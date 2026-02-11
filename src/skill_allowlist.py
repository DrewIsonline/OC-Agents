#!/usr/bin/env python3
"""
=============================================================================
Skill Allowlist Management
=============================================================================
CLI tool for managing the skill allowlist: adding, reviewing, and
approving/rejecting skills.
"""

import os
import sys
import hashlib
import argparse
from typing import Optional
from datetime import datetime

import psycopg2
from psycopg2.extras import RealDictCursor, Json


class SkillManager:
    """Manages skill allowlist operations."""

    def __init__(self):
        self.conn = psycopg2.connect(
            dbname=os.getenv('POSTGRES_DB', 'openclaw'),
            user=os.getenv('POSTGRES_USER', 'openclaw'),
            password=os.getenv('POSTGRES_PASSWORD'),
            host=os.getenv('POSTGRES_HOST', 'postgres'),
            port=os.getenv('POSTGRES_PORT', '5432'),
            cursor_factory=RealDictCursor
        )

    def list_skills(self, status: Optional[str] = None):
        """List all skills, optionally filtered by status."""
        cursor = self.conn.cursor()

        if status:
            cursor.execute(
                "SELECT * FROM skills WHERE status = %s ORDER BY created_at DESC",
                (status,)
            )
        else:
            cursor.execute("SELECT * FROM skills ORDER BY status, created_at DESC")

        skills = cursor.fetchall()

        print(f"\n{'NAME':<30} {'SOURCE':<15} {'STATUS':<15} {'REVIEWED BY':<20}")
        print("-" * 80)

        for skill in skills:
            print(f"{skill['name']:<30} {skill['source']:<15} {skill['status']:<15} {skill['reviewed_by'] or 'N/A':<20}")

        print(f"\nTotal: {len(skills)} skills\n")

    def add_skill(self, name: str, description: str, source: str = 'custom',
                  code_path: Optional[str] = None, permissions: Optional[dict] = None):
        """Add a new skill to the allowlist."""
        cursor = self.conn.cursor()

        code_hash = None
        if code_path:
            with open(code_path, 'r') as f:
                code = f.read()
                code_hash = hashlib.sha256(code.encode()).hexdigest()

        try:
            cursor.execute("""
                INSERT INTO skills (name, description, source, status, code_hash, permissions)
                VALUES (%s, %s, %s, 'pending', %s, %s)
                RETURNING id
            """, (name, description, source, code_hash, Json(permissions or {})))

            skill_id = cursor.fetchone()['id']
            self.conn.commit()

            print(f"✓ Added skill '{name}' (ID: {skill_id}) - Status: pending review")

        except psycopg2.IntegrityError:
            print(f"✗ Error: Skill '{name}' already exists")
            self.conn.rollback()

    def approve_skill(self, name: str, reviewer: str):
        """Approve a skill."""
        cursor = self.conn.cursor()

        cursor.execute("""
            UPDATE skills
            SET status = 'approved',
                reviewed_by = %s,
                reviewed_at = NOW()
            WHERE name = %s
            RETURNING id
        """, (reviewer, name))

        result = cursor.fetchone()

        if result:
            self.conn.commit()
            print(f"✓ Approved skill '{name}'")
        else:
            print(f"✗ Error: Skill '{name}' not found")

    def reject_skill(self, name: str, reviewer: str):
        """Reject a skill."""
        cursor = self.conn.cursor()

        cursor.execute("""
            UPDATE skills
            SET status = 'rejected',
                reviewed_by = %s,
                reviewed_at = NOW()
            WHERE name = %s
            RETURNING id
        """, (reviewer, name))

        result = cursor.fetchone()

        if result:
            self.conn.commit()
            print(f"✓ Rejected skill '{name}'")
        else:
            print(f"✗ Error: Skill '{name}' not found")

    def show_skill(self, name: str):
        """Show detailed information about a skill."""
        cursor = self.conn.cursor()

        cursor.execute("SELECT * FROM skills WHERE name = %s", (name,))
        skill = cursor.fetchone()

        if not skill:
            print(f"✗ Error: Skill '{name}' not found")
            return

        print(f"\nSkill: {skill['name']}")
        print(f"Description: {skill['description']}")
        print(f"Source: {skill['source']}")
        print(f"Status: {skill['status']}")
        print(f"Code Hash: {skill['code_hash'] or 'N/A'}")
        print(f"Reviewed By: {skill['reviewed_by'] or 'N/A'}")
        print(f"Reviewed At: {skill['reviewed_at'] or 'N/A'}")
        print(f"Permissions: {skill['permissions']}")
        print(f"Created: {skill['created_at']}")
        print()

    def delete_skill(self, name: str):
        """Delete a skill from the allowlist."""
        cursor = self.conn.cursor()

        cursor.execute("DELETE FROM skills WHERE name = %s RETURNING id", (name,))
        result = cursor.fetchone()

        if result:
            self.conn.commit()
            print(f"✓ Deleted skill '{name}'")
        else:
            print(f"✗ Error: Skill '{name}' not found")

    def close(self):
        """Close database connection."""
        self.conn.close()


def main():
    """Main CLI entry point."""
    parser = argparse.ArgumentParser(
        description='OpenClaw Skill Allowlist Management',
        formatter_class=argparse.RawDescriptionHelpFormatter
    )

    subparsers = parser.add_subparsers(dest='command', help='Commands')

    # List command
    list_parser = subparsers.add_parser('list', help='List skills')
    list_parser.add_argument('--status', choices=['pending', 'approved', 'rejected'],
                            help='Filter by status')

    # Add command
    add_parser = subparsers.add_parser('add', help='Add a new skill')
    add_parser.add_argument('name', help='Skill name')
    add_parser.add_argument('description', help='Skill description')
    add_parser.add_argument('--source', default='custom',
                           choices=['builtin', 'custom', 'community'],
                           help='Skill source')
    add_parser.add_argument('--code', help='Path to skill code file')

    # Approve command
    approve_parser = subparsers.add_parser('approve', help='Approve a skill')
    approve_parser.add_argument('name', help='Skill name')
    approve_parser.add_argument('--reviewer', required=True, help='Reviewer name')

    # Reject command
    reject_parser = subparsers.add_parser('reject', help='Reject a skill')
    reject_parser.add_argument('name', help='Skill name')
    reject_parser.add_argument('--reviewer', required=True, help='Reviewer name')

    # Show command
    show_parser = subparsers.add_parser('show', help='Show skill details')
    show_parser.add_argument('name', help='Skill name')

    # Delete command
    delete_parser = subparsers.add_parser('delete', help='Delete a skill')
    delete_parser.add_argument('name', help='Skill name')

    args = parser.parse_args()

    if not args.command:
        parser.print_help()
        sys.exit(1)

    manager = SkillManager()

    try:
        if args.command == 'list':
            manager.list_skills(args.status)
        elif args.command == 'add':
            manager.add_skill(args.name, args.description, args.source, args.code)
        elif args.command == 'approve':
            manager.approve_skill(args.name, args.reviewer)
        elif args.command == 'reject':
            manager.reject_skill(args.name, args.reviewer)
        elif args.command == 'show':
            manager.show_skill(args.name)
        elif args.command == 'delete':
            manager.delete_skill(args.name)
    finally:
        manager.close()


if __name__ == '__main__':
    main()
