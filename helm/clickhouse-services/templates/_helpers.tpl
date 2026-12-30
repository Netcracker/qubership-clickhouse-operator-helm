{{/* vim: set filetype=mustache: */}}

{{- define "clickhouse.isS3Enabled" -}}
  {{ if eq (lower .Values.backupDaemon.storage.remote) "s3" }}
    {{- printf "true" -}}
  {{- else if .Values.disasterRecovery -}}
    {{- if .Values.disasterRecovery.replicator.s3 -}}
      {{- printf "true" -}}
    {{- else -}}
      {{- printf "false" -}}
    {{- end -}}
  {{- else -}}
    {{- printf "false" -}}
  {{- end -}}
{{- end -}}

{{- define "clickhouse.globalContainerSecurityContext" -}}
allowPrivilegeEscalation: false
capabilities:
  drop: ["ALL"]
readOnlyRootFilesystem: true
seccompProfile:
  type: "RuntimeDefault"
{{- end -}}

{{- define "clickhouse.globalPodSecurityContext" -}}
runAsNonRoot: true
seccompProfile:
  type: "RuntimeDefault"
{{- if .Values.securityContext }}
{{ toYaml .Values.securityContext }}
{{- else if not (.Capabilities.APIVersions.Has "apps.openshift.io/v1") }}
runAsUser: 101
fsGroup: 101
{{- end -}}
{{- end -}}  

{{- define "clickhouse.pvcAnnotations" -}}
{{- $pvc := default dict .Values.pvc }}
{{- $meta := default dict $pvc.metadata }}
{{- $annotations := default dict $meta.annotations }}
{{- $customKeys := keys $annotations | sortAlpha | join "," }}
    deployment.netcracker.com/custom-annotations: {{ $customKeys | quote }}
{{- range $k, $v := $annotations }}
    {{ $k }}: {{ $v | quote }}
{{- end }}
{{- end }}

{{- define "docker_ch_backup_orch.image" -}}
  {{- printf "%s" .Values.backupDaemon.orchestrator.image -}}
{{- end -}}

{{- define "docker_ch_dbaas.image" -}}
  {{- printf "%s" .Values.dbaas.dockerImage -}}
{{- end -}}

{{- define "docker_ch_site_manager.image" -}}
  {{- printf "%s" .Values.disasterRecovery.siteManager.image -}}
{{- end -}}

{{- define "clickhouseIntegrationTests.image" -}}
  {{- printf "%s" .Values.integrationTests.image -}}
{{- end -}}

{{- define "clickhouse_backup.envs" -}}
{{- range $key, $val := .Values.backupDaemon.orchestrator.envs }}
  - name: {{ $key }}
    value: {{ $val | quote }}
{{- if eq $key "BACKUP_SCHEDULE" }}
  - name: "FAKE_BACKUP_SCHEDULE"
    value: {{ $val | quote }}
{{- end }}
{{- end }}
{{ if eq (lower .Values.backupDaemon.storage.remote) "s3" }}
  - name: S3_ENABLED
    value: "true"
  - name: S3_URL
    value: {{ .Values.backupDaemon.storage.s3.endpoint | quote }}
  - name: S3_BUCKET
    value: {{ .Values.backupDaemon.storage.s3.bucket | quote }}
  - name: BACKUP_DAEMON_SECRETS_DIR
    value: /var/run/secrets/clickhouse/s3-remote-storage-credentials
{{ end }}
{{- end }}

{{- define "monitoring.install" -}}
  {{- if and (ne (.Values.MONITORING_ENABLED | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.MONITORING_ENABLED }}
  {{- else -}}
    {{- if or (eq (.Values.clickhouseCluster.serviceMonitor | toString) "true") (eq (.Values.clickhouseCluster.serviceMonitor | toString) "enable")  }}true{{ else }}false{{ end }}
  {{- end -}}
{{- end -}}

{{- define "clickhouse.integrationTests.adminPassword" -}}
  {{- if and (ne (.Values.INFRA_CLICKHOUSE_ADMIN_PASSWORD | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.INFRA_CLICKHOUSE_ADMIN_PASSWORD | toString }}
  {{- else -}}
    {{- default "clickhouse" .Values.clickhouseCluster.users.clickhouse.password -}}
  {{- end -}}
{{- end -}}

{{- define "find_image" -}}
  {{- $image := .default -}}
  {{ printf "%s" $image }}
{{- end -}}

{{- define "supplementary-tests.monitoredImages" -}}
  {{- if eq (.Values.backupDaemon.install | toString) "yes" -}}
    {{- printf "deployment clickhouse-backup-orchestrator clickhouse-backup-orchestrator %s, " (include "find_image" (dict "SERVICE_NAME" "docker_ch_backup_orch" "vals" .Values "default" .Values.backupDaemon.orchestrator.image)) -}}
  {{- end -}}
  {{- if .Values.dbaas.install -}}
    {{- printf "deployment nc-dbaas-clickhouse-adapter nc-dbaas-clickhouse-adapter %s, " (include "find_image" (dict "SERVICE_NAME" "docker_ch_dbaas_adapter" "vals" .Values "default" .Values.dbaas.dockerImage)) -}}
  {{- end -}}
  {{- if .Values.integrationTests.install -}}
    {{- printf "deployment clickhouse-integration-tests clickhouse-integration-tests %s" (include "find_image" (dict "SERVICE_NAME" "docker_ch_integration_tests" "vals" .Values "default" .Values.integrationTests.image)) -}}
  {{- end -}}
{{- end -}}

{{- define "clickhouse.smServiceAccount" -}}
  {{- if .Values.disasterRecovery.siteManager.httpAuth.smServiceAccountName -}}
    {{- .Values.disasterRecovery.siteManager.httpAuth.smServiceAccountName -}}
  {{- else -}}
    {{- if .Values.disasterRecovery.siteManager.httpAuth.smSecureAuth -}}
      {{- "site-manager-sa" -}}
    {{- else -}}
      {{- "sm-auth-sa" -}}
    {{- end -}}
  {{- end -}}
{{- end -}}


{{- define "clickhouse.smEnvs" }}
{{- if .Values.disasterRecovery.siteManager }}
{{- if .Values.disasterRecovery.siteManager.httpAuth.enabled }}
            - name: NC_SM_NAMESPACE
              value: {{ .Values.disasterRecovery.siteManager.httpAuth.smNamespace | default "site-manager" }}
            - name: NC_SM_AUTH_SA
              value: {{ include "clickhouse.smServiceAccount" . }}
            - name: NC_SM_HTTP_AUTH
              value: "true"
            - name: NC_SM_CUSTOM_AUDIENCE
              value: {{ .Values.disasterRecovery.siteManager.httpAuth.customAudience | default "sm-services" }}
{{ else }}
            - name: NC_SM_HTTP_AUTH
              value: "false"
{{- end }}
{{- end }}
{{- end }}

{{/*
Protocol for Site Manager
*/}}
{{- define "siteManager.protocol" -}}
{{- if .Values.tls.enabled }}
  {{- "https" -}}
{{- else -}}
  {{- "http" -}}
{{- end -}}
{{- end -}}

{{/*
DRD Port
*/}}
{{- define "siteManager.port" -}}
  {{- if .Values.tls.enabled }}
    {{- "8443" -}}
  {{- else -}}
    {{- "8080" -}}
  {{- end -}}
{{- end -}}

{{/* Kubernetes labels */}}
{{- define "kubernetes.labels" -}}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/name: {{ default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/component: "backend"
app.kubernetes.io/part-of: "clickhouse-services"
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{/*
Clickhouse adapter host
*/}}
{{- define "clickhouse.adapter.host" -}}
{{ default "nc-dbaas-clickhouse-adapter" .Values.dbaas.adapter.address | trimPrefix "https://" | trimPrefix "http://" | trimSuffix ":8080" | trimSuffix ":8443" }}
{{- end -}}

{{/*
Whether clickhouse certificates are specified
*/}}
{{- define "clickhouse.certificatesSpecified" -}}
  {{- $filled := false -}}
  {{- range $key, $value := .Values.tls.certificates -}}
    {{- if $value -}}
        {{- $filled = true -}}
    {{- end -}}
  {{- end -}}
  {{- $filled -}}
{{ end }}

{{/*
DNS names used to generate SSL certificate with "Subject Alternative Name" field
*/}}
{{- define "clickhouse.certDnsNames" -}}
  {{- $dnsNames := list "localhost" "clickhouse-backup-orchestrator" (printf "%s.%s" "clickhouse-backup-orchestrator" .Release.Namespace) (printf "%s.%s.svc" "clickhouse-backup-orchestrator" .Release.Namespace) -}}
  {{- $dnsNames = concat $dnsNames (list (include "clickhouse.adapter.host" .) (printf "%s.svc" (include "clickhouse.adapter.host" .)) (printf "%s.%s" (include "clickhouse.adapter.host" .) .Release.Namespace)  (printf "%s.%s.svc" (include "clickhouse.adapter.host" .) .Release.Namespace)) -}}
  {{- $dnsNames = concat $dnsNames .Values.tls.generateCerts.subjectAlternativeName.additionalDnsNames -}}
  {{- $dnsNames = concat $dnsNames (list "clickhouse-replicator" (printf "%s.%s" "clickhouse-replicator" .Release.Namespace) (printf "%s.%s.svc" "clickhouse-replicator" .Release.Namespace)) -}}
  {{- $dnsNames | toYaml -}}
{{- end -}}
{{/*
IP addresses used to generate SSL certificate with "Subject Alternative Name" field
*/}}
{{- define "clickhouse.certIpAddresses" -}}
  {{- $ipAddresses := list "127.0.0.1" -}}
  {{- $ipAddresses = concat $ipAddresses .Values.tls.generateCerts.subjectAlternativeName.additionalIpAddresses -}}
  {{- $ipAddresses | toYaml -}}
{{- end -}}

{{/*
Get TLS secret name for services
*/}}
{{- define "clickhouse.certServicesSecret" -}}
{{ printf "%s-services" .Values.tls.certificateSecretName }}
{{- end -}}

{{- define "clickhouse.dbaas.user" -}}
  {{ .Values.dbaas.clickhouse.username -}}
{{- end -}}

{{- define "clickhouse.dbaas.password" -}}
  {{ .Values.dbaas.clickhouse.password -}}
{{- end -}}

{{- define "clickhouse.dbaas.aggregator.user" -}}
  {{- .Values.dbaas.aggregator.registrationUsername -}}
{{- end -}}

{{- define "clickhouse.dbaas.aggregator.password" -}}
  {{- .Values.dbaas.aggregator.registrationPassword -}}
{{- end -}}

{{/*
Basic auth credentials the DBaaS Adapter authorizes incoming requests with. These must be
materialized in the secret rather than left empty, because the DBaaS Operator reads the
secret to call the adapter when declarative physical database registration is used.
The defaults match the adapter's own built-in fallbacks.
*/}}
{{- define "clickhouse.dbaas.adapter.user" -}}
{{- $adapter := default dict .Values.dbaas.adapter -}}
{{- default "dbaas-aggregator" $adapter.username -}}
{{- end -}}

{{- define "clickhouse.dbaas.adapter.password" -}}
{{- $adapter := default dict .Values.dbaas.adapter -}}
{{- default "dbaas-aggregator" $adapter.password -}}
{{- end -}}

{{/*
Address the DBaaS Adapter is reachable at from outside its own pod. Kept in one place so
the adapter Deployment and the PhysicalDatabase custom resource cannot disagree on the
scheme and port actually served. TLS is detected the same way the adapter does it, which
only serves HTTPS when INTERNAL_TLS_ENABLED is exactly "true", so a string such as "false"
does not switch the address to HTTPS.
*/}}
{{- define "clickhouse.dbaas.adapter.address" -}}
{{- $adapter := default dict .Values.dbaas.adapter -}}
{{- if $adapter.address -}}
  {{- $adapter.address -}}
{{- else if eq (toString .Values.INTERNAL_TLS_ENABLED) "true" -}}
  {{- printf "https://nc-dbaas-clickhouse-adapter.%s:8443" .Release.Namespace -}}
{{- else -}}
  {{- printf "http://nc-dbaas-clickhouse-adapter.%s:8080" .Release.Namespace -}}
{{- end -}}
{{- end -}}

{{/*
Namespace the DBaaS Operator runs in
*/}}
{{- define "clickhouse.dbaas.operatorNamespace" -}}
{{- $dbaas := default dict .Values.dbaas -}}
{{- $explicit := toString (dig "declarativeRegistration" "operatorNamespace" "" $dbaas) -}}
{{- if ne $explicit "" -}}
  {{- $explicit -}}
{{- else -}}
  {{- $address := toString (dig "aggregator" "registrationAddress" "" $dbaas) -}}
  {{- $host := first (splitList ":" (last (splitList "://" $address))) -}}
  {{- $parts := splitList "." $host -}}
  {{- $namespace := "" -}}
  {{- if ge (len $parts) 2 -}}
    {{- $namespace = index $parts 1 -}}
  {{- end -}}
  {{- if or (eq $namespace "") (regexMatch "^[0-9]+$" $namespace) -}}
    {{- fail (printf "dbaas.aggregator.registrationAddress %q names no namespace. Set it to http://<aggregator>.<namespace>:<port> or set dbaas.declarativeRegistration.operatorNamespace." $address) -}}
  {{- end -}}
  {{- $namespace -}}
{{- end -}}
{{- end -}}

{{/*
Whether the DBaaS Operator registers this physical database from a PhysicalDatabase
custom resource. Decided once here from the CRD API capability so that the custom
resource, its secret RBAC and the adapter's own mode can never disagree.
*/}}
{{- define "clickhouse.dbaas.declarativeRegistration" -}}
{{- and .Values.dbaas.install (.Capabilities.APIVersions.Has "dbaas.netcracker.com/v1/PhysicalDatabase") | ternary "true" "" -}}
{{- end -}}

{{/*
Renders the base YAML mapping with the override keys applied on top, so that each key appears once.
*/}}
{{- define "clickhouse.overrideYaml" -}}
{{- $result := .base | fromYaml -}}
{{- range $key, $value := .override -}}
{{- $_ := set $result $key $value -}}
{{- end -}}
{{- toYaml $result -}}
{{- end -}}
