// Copyright 2024-2025 NetCracker Technology Corporation
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package driver

import (
	"database/sql"
	"fmt"
	"strings"
	"time"

	"github.com/ClickHouse/clickhouse-go/v2"
	"github.com/Netcracker/qubership-clickhouse-backup-orchestrator/pkg/constants"
	"github.com/Netcracker/qubership-clickhouse-backup-orchestrator/pkg/utils"
	"go.uber.org/zap"
)

var (
	log = utils.GetLogger()
)

func GetDatabaseList(chHosts []string) ([]string, error) {
	var (
		database string
		dbC      *sql.DB
		err      error
	)

	databases := make([]string, 0)

	if len(chHosts) > 0 {
		dbC, err = getChDb(chHosts[0], constants.DefaultDb)
		if err != nil {
			return nil, err
		}
	}
	defer func() { _ = dbC.Close() }()

	rows, err := dbC.Query(`SELECT name FROM system.databases where name not like 'default' and name not like 'system';`)
	if err != nil {
		log.Error("Can't perform query: SHOW DATABASES NOT LIKE 'system'", zap.Error(err))
		return nil, err
	}

	defer func() { _ = rows.Close() }()

	for rows.Next() {
		if err = rows.Scan(&database); err != nil {
			log.Error("Can't get response from rows", zap.Error(err))
			return nil, err
		}
		if strings.ToLower(database) != "information_schema" {
			databases = append(databases, database)
		}
	}

	return databases, nil
}

func DropDatabases(chHost string, databases []string) error {
	var (
		rows *sql.Rows
		dbC  *sql.DB
		err  error
	)

	dbC, err = getChDb(chHost, constants.DefaultDb)
	if err != nil {
		return err
	}
	defer func() { _ = dbC.Close() }()

	for _, database := range databases {
		//we don't want to drop this one, coz we need to connect to any db
		if database != "default" {
			rows, err = dbC.Query(fmt.Sprintf("DROP DATABASE IF EXISTS %s ON CLUSTER '{cluster}' SYNC", database))
		}
		if err != nil {
			log.Error("Can't perform query: DROP DATABASE", zap.Error(err))
			return err
		}
	}

	defer func() { _ = rows.Close() }()
	return nil
}

func GetQueueSizeForHostAndDb(chHost, db string) (string, error) {
	dbC, err := getChDb(chHost, db)
	if err != nil {
		return "", err
	}

	defer func() { _ = dbC.Close() }()
	var qSize string
	rows, err := dbC.Query("SELECT sum(queue_size) as q FROM system.replicas;")
	if err != nil {
		return "", err
	}
	for rows.Next() {
		if err = rows.Scan(&qSize); err != nil {
			log.Error("Can't get response from rows", zap.Error(err))
			return qSize, err
		}
	}
	return qSize, nil
}

func getChDb(chHost, database string) (*sql.DB, error) {
	log.Info(fmt.Sprintf("will connect to ch host: %s,port: %s ch database: %s", chHost, utils.GetDbPort(), database))
	dbC := clickhouse.OpenDB(&clickhouse.Options{
		Addr: []string{chHost + ":" + utils.GetDbPort()},
		Auth: clickhouse.Auth{
			Database: database,
			Username: utils.GetClickhouseUserName(),
			Password: utils.GetClusterPassword(),
		},
		Settings: clickhouse.Settings{
			"max_execution_time": 60,
		},
		DialTimeout: 10 * time.Second,
		TLS:         utils.GetTlsConfig(),
	})

	if err := dbC.Ping(); err != nil {
		if exception, ok := err.(*clickhouse.Exception); ok {
			log.Error(fmt.Sprintf("[%d] %s \n%s\n", exception.Code, exception.Message, exception.StackTrace))
		} else {
			log.Error("No connection to database", zap.Error(err))
			return nil, err
		}
	}
	return dbC, nil
}

func DropMarkCache(chHost string) error {
	dbC, err := getChDb(chHost, constants.DefaultDb)
	if err != nil {
		return err
	}

	_, err = dbC.Exec("SYSTEM DROP MARK CACHE")
	if err != nil {
		log.Error(fmt.Sprintf("[Host %s] Can't perform query: SYSTEM DROP MARK CACHE", chHost), zap.Error(err))
		return err
	}

	return nil
}
