# Copyright 2024-2025 NetCracker Technology Corporation
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import os
import sys
import time

sys.path.append('./tests/shared/lib')
from PlatformLibrary import PlatformLibrary  # noqa: E402


# Helper class to recursively convert dict to object with attribute access
class DictToObject:
    def __init__(self, d):
        for k, v in d.items():
            if isinstance(v, dict):
                setattr(self, k, DictToObject(v))
            elif isinstance(v, list):
                setattr(self, k, [DictToObject(i) if isinstance(i, dict) else i for i in v])
            else:
                setattr(self, k, v)


environ = os.environ
namespace = environ.get("NAMESPACE")
timeout = int(environ.get('READINESS_TIMEOUT', 500))
timeout_before_start = int(environ.get('TIMEOUT_BEFORE_START', 30))

if __name__ == '__main__':
    print(f'Waiting for {timeout_before_start} seconds')
    time.sleep(timeout_before_start)
    try:
        k8s_library = PlatformLibrary("true")
    except Exception:
        exit(1)
    timeout_start = time.time()
    clickhouse_cr = k8s_library.get_custom_resource(
        'clickhouse.altinity.com/v1', 'ClickHouseInstallation', namespace, 'cluster')

    # Convert dict to object for attribute access
    clickhouse_cr_obj = DictToObject(clickhouse_cr)

    clickhouse_replicas = clickhouse_cr_obj.spec.configuration.clusters[0].layout.replicasCount
    clickhouse_shards = clickhouse_cr_obj.spec.configuration.clusters[0].layout.shardsCount
    if clickhouse_shards is None:
        print('Shards count is not set. Defaulting to 1')
        clickhouse_shards = 1
    clickhouse_expected_pods = clickhouse_replicas * clickhouse_shards

    print(f'Clickhouse Replicas and Shards Count From CR: {clickhouse_expected_pods}')
    readiness_clickhouse = False
    while time.time() < timeout_start + timeout:
        try:
            click_stateful_sets = k8s_library.get_stateful_sets(namespace)
            names = []
            for stateful in click_stateful_sets:
                names.append(stateful.metadata.name)
            active_stateful_sets = k8s_library.get_active_stateful_sets_count(names, namespace)
            print(f'Current Active Stateful Sets: {active_stateful_sets}, waiting: {clickhouse_expected_pods}')
        except Exception:
            time.sleep(10)
            continue
        if clickhouse_expected_pods == active_stateful_sets:
            readiness_clickhouse = True
            time.sleep(20)
            break
        time.sleep(10)
    print('Start to check if clickhouse-backup-orchestrator pod available')
    try:
        backup_deployment = k8s_library.get_deployment_entity("clickhouse-backup-orchestrator", namespace)
    except Exception:
        backup_deployment = None
    readiness_backup = False
    if backup_deployment:
        timeout_start = time.time()
        while time.time() < timeout_start + timeout:
            try:
                all_pods_in_project = k8s_library.get_pods(namespace)
                for pod in all_pods_in_project:
                    if (pod.metadata.labels.get('app') == 'clickhouse-backup-orchestrator'
                            and pod.status.container_statuses[0].ready):
                        readiness_backup = True
                        break
            except Exception:
                pass
            if readiness_backup:
                break
            time.sleep(10)
    else:
        readiness_backup = True
    if readiness_clickhouse and readiness_backup:
        print('Clickhouse and Clickhouse-backup-orchestrator are running, start tests...')
        exit(0)
    print(f'Some component is not running! Clickhouse: {readiness_clickhouse}, '
          f'Clickhouse-backup-orchestrator: {readiness_backup}')
    exit(1)
