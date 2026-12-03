"""Fail-closed deployment intent and protected-environment policy checks."""
import json
import os
import subprocess


def verify_intent(env):
    expected = {
        'GITHUB_REPOSITORY': 'Abdul-Wasia/SchoolSync', 'GITHUB_EVENT_NAME': 'workflow_dispatch',
        'GITHUB_REF': 'refs/heads/main', 'DEPLOY_ENABLED': 'true',
        'DEPLOY_REQUESTED': 'true', 'BACKUP_MIGRATION_CONFIRMED': 'true',
    }
    if any(env.get(key) != value for key, value in expected.items()):
        raise ValueError('Production deployment was not explicitly enabled/requested/confirmed on the approved repository/main branch.')
    if not env.get('GITHUB_SHA') or env.get('CONFIRM_RELEASE_SHA') != env['GITHUB_SHA']:
        raise ValueError('Production SHA confirmation does not match this workflow commit.')


def verify_environment(policy):
    reviewers = [rule for rule in policy.get('protection_rules', []) if rule.get('type') == 'required_reviewers']
    if not any(rule.get('reviewers') and rule.get('prevent_self_review') for rule in reviewers):
        raise ValueError('production environment must have reviewers and prevent self-review before Azure login.')
    if not (policy.get('deployment_branch_policy') or {}).get('protected_branches'):
        raise ValueError('production environment must restrict deployments to protected branches.')


def main():
    verify_intent(os.environ)
    # Read only policy metadata, never secret values. A 403/404 or malformed
    # response fails the job before azure/login, rather than bypassing approval.
    result = subprocess.run(['gh', 'api', 'repos/Abdul-Wasia/SchoolSync/environments/production'],
                            check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    verify_environment(json.loads(result.stdout))
    print('Explicit production intent and protected-environment policy verified.')


if __name__ == '__main__':
    try:
        main()
    except Exception:
        raise SystemExit('Production gate failed. Review intent/environment read permissions and approval configuration; Azure login was not attempted.')
