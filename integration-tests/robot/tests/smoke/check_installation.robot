*** Variables ***
${DATABASE}                             robot_test1
${TABLE}                                test_insert_robot1

*** Settings ***
Resource            ../Lib/lib.robot
Suite Setup         Load Clickhouse Secrets

*** Test Cases ***
Check Status Of Pods
    [Tags]  smoke  clickhouse
    @{list_pods}=  Get Pods  ${NAMESPACE}
    Check Status Of Pods  ${list_pods}

Check CRUD Operations
    [Tags]  smoke  clickhouse
    Create Database  ${DATABASE}
    Create Table  ${DATABASE}  ${TABLE}
    ${record}=  Insert Test Record  ${DATABASE}  ${TABLE}
    ${id}=  Set Variable  ${record}[0]
    Update Test Record  ${DATABASE}  ${TABLE}  ${id}
    Delete Test Record  ${DATABASE}  ${TABLE}  ${id}
    [Teardown]  Run Keywords  Delete Table  ${DATABASE}  ${TABLE}
    ...  AND  Delete Database  ${DATABASE}

