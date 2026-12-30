{{/* vim: set filetype=mustache: */}}

{{/* Return name for gateway */}}
{{- define "clickhouse.gateway.name" -}}
{{- if and .Values.GATEWAY_SYSTEM_NAME .Values.global.cloudIntegrationEnabled }}
{{- .Values.GATEWAY_SYSTEM_NAME }}
{{- else }}
{{- default "default-external-gateway" .Values.clickhouseCluster.ingressHttp.gatewayName }}
{{- end -}}
{{- end -}}

{{/* Return namespace for gateway */}}
{{- define "clickhouse.gateway.namespace" -}}
{{- if and .Values.GATEWAY_SYSTEM_NAMESPACE .Values.global.cloudIntegrationEnabled }}
{{- .Values.GATEWAY_SYSTEM_NAMESPACE }}
{{- else }}
{{- default "gateway-system" .Values.clickhouseCluster.ingressHttp.gatewayNamespace }}
{{- end -}}
{{- end -}}

{{/*
Return type for gateway
*/}}
{{- define "clickhouse.gateway.type" -}}
{{- if and .Values.GATEWAY_SYSTEM_TYPE .Values.global.cloudIntegrationEnabled }}
{{- .Values.GATEWAY_SYSTEM_TYPE }}
{{- else }}
{{- default "legacy-ingress" .Values.clickhouseCluster.ingressHttp.gatewayType }}
{{- end -}}
{{- end -}}

{{- define "clickhouse.pvcAnnotations" -}}
{{- $pvc := default dict .Values.pvc }}
{{- $meta := default dict $pvc.metadata }}
{{- $annotations := default dict $meta.annotations }}
{{- $customKeys := keys $annotations | sortAlpha | join "," }}
metadata:
  annotations:
    deployment.netcracker.com/custom-annotations: {{ $customKeys | quote }}
{{- range $k, $v := $annotations }}
    {{ $k }}: {{ $v | quote }}
{{- end }}
{{- end }}

{{- define "clickhouse.image" -}}
  {{- printf "%s" .Values.clickhouseCluster.image -}}
{{- end -}}


{{- define "clickhouse-operator.image" -}}
  {{- printf "%s" .Values.clickhouseOperator.image -}}
{{- end -}}


{{- define "metrics-exporter.image" -}}
  {{- printf "%s" .Values.clickhouseOperator.metricsExporterImage -}}
{{- end -}}


{{- define "docker_ch_backup.image" -}}
  {{- printf "%s" .Values.backupDaemon.image -}}
{{- end -}}

{{- define "docker_ch_backup-sidecar.image" -}}
  {{- printf "%s" .Values.backupDaemon.storage.nfs.imageSidecar -}}
{{- end -}}

{{/*
*/}}
{{- define "clickhouse.backupS3SslSecretName" -}}
  {{- $s3 := default dict .Values.backupDaemon.storage.s3 -}}
  {{- if $s3.sslCert -}}
    {{- if $s3.sslSecretName -}}
      {{- $s3.sslSecretName -}}
    {{- else -}}
      {{- printf "backup-daemon-s3-tls-secret" -}}
    {{- end -}}
  {{- else if $s3.sslSecretName -}}
    {{- $s3.sslSecretName -}}
  {{- else -}}
    {{- printf "" -}}
  {{- end -}}
{{- end -}}

{{/*
Returns "true" when a custom S3 CA certificate (from sslCert or sslSecretName) is configured
*/}}
{{- define "clickhouse.backupS3SslEnabled" -}}
  {{- $s3 := default dict .Values.backupDaemon.storage.s3 -}}
  {{- if or $s3.sslCert $s3.sslSecretName -}}
    {{- printf "true" -}}
  {{- else -}}
    {{- printf "false" -}}
  {{- end -}}
{{- end -}}

{{/*
Returns "true" when S3 TLS certificate verification is explicitly disabled
while a custom CA certificate is configured
*/}}
{{- define "clickhouse.backupS3SslConflict" -}}
  {{- $s3 := default dict .Values.backupDaemon.storage.s3 -}}
  {{- if and (or $s3.sslCert $s3.sslSecretName) (eq (toString $s3.disable_cert_verification) "true") -}}
    {{- printf "true" -}}
  {{- else -}}
    {{- printf "false" -}}
  {{- end -}}
{{- end -}}

{{- define "clickhouse_backup" -}}
- name: clickhouse-backup
  image: {{ template "docker_ch_backup.image" . }}
  command:
    - sh
    - '-c'
    - clickhouse-backup server
  ports:
    - name: backup
      containerPort: 7171
      protocol: TCP
  env:
    {{ if .Values.tls.enabled }}
    - name: API_SECURE
      value: "true"
    - name: API_PRIVATE_KEY_FILE
      value: "/etc/clickhouse-server/certs/tls.key"
    - name: API_CERTIFICATE_FILE
      value: "/etc/clickhouse-server/certs/tls.crt"
    {{ end }}
    - name: CLICKHOUSE_BACKUP_CONFIG
      value: /backup-config/clickhouse-backup-config.yaml
    {{ if eq (include "clickhouse.isS3Enabled" .) "true" }}
    {{- $s3 := default dict .Values.backupDaemon.storage.s3 }}
    - name: ALLOW_EMPTY_BACKUPS
      value: 'true'
    {{ if eq (include "clickhouse.backupS3SslEnabled" .) "true" }}
    - name: SSL_CERT_DIR
      value: /etc/ssl/certs:/var/run/secrets/clickhouse/s3-ssl-ca
    {{ end }}
    {{ end }}
{{- range $key, $val := .Values.backupDaemon.envs }}
    - name: {{ $key }}
      value: {{ $val | quote }}
{{- end }}

  resources:
{{ toYaml .Values.backupDaemon.resources | indent 4 }}
  volumeMounts:
    - name: backup-config
      mountPath: /backup-config
    - name: clickhouse-pvc
      mountPath: /var/lib/clickhouse
    - name: tmp
      mountPath: /tmp
{{- if and .Values.tls.enabled }}
    - name: {{ .Values.tls.certificateSecretName }}
      mountPath: /etc/clickhouse-server/certs/
      readOnly: true
{{- end }}
    - name: ch-credentials
      mountPath: /var/run/secrets/clickhouse/ch-credentials
      readOnly: true
{{- if eq (include "clickhouse.isS3Enabled" .) "true" }}
    {{- $s3 := default dict .Values.backupDaemon.storage.s3 }}
    - name: s3-remote-storage-credentials-ch-backup
      mountPath: /var/run/secrets/clickhouse/s3-remote-storage-credentials-ch-backup
      readOnly: true
{{- if eq (include "clickhouse.backupS3SslEnabled" .) "true" }}
    - name: s3-ssl-ca-secret
      mountPath: /var/run/secrets/clickhouse/s3-ssl-ca
      readOnly: true
      items:
        - key: ca.crt
          path: ca.crt
{{- end }}
{{- end }}
  imagePullPolicy: IfNotPresent
  livenessProbe:
    tcpSocket:
      port: 7171
    initialDelaySeconds: 60
    timeoutSeconds: 10
    periodSeconds: 25
    successThreshold: 1
    failureThreshold: 3
  readinessProbe:
    tcpSocket:
      port: 7171
    initialDelaySeconds: 60
    timeoutSeconds: 10
    periodSeconds: 25
    successThreshold: 1
    failureThreshold: 3
  securityContext:
    {{- include "clickhouse.globalContainerSecurityContext" . | nindent 4 }}
    {{- with .Values.backupDaemon.securityContext.container }}
    {{- toYaml . | nindent 4 -}}
    {{- end }}
{{- end }}

{{- define "clickhouse_backup_sidecar" -}}
- name: clickhouse-backup-sidecar
  image: {{ template "docker_ch_backup-sidecar.image" . }}
  ports:
    - name: backup
      containerPort: 7172
      protocol: TCP
  env:
    - name: BACKUP_DIR
      value: /var/lib/clickhouse/data/backup
    - name:  NFS_MOUNT_POINT
      value: /nfsbackups
{{- if and .Values.tls.enabled }}
    - name: TLS_ENABLED
      value: "true"
{{- end }}
  resources:
{{ toYaml .Values.backupDaemon.storage.nfs.resources | indent 4 }}
  volumeMounts:
    - name: clickhouse-pvc
      mountPath: /var/lib/clickhouse
    - name: tmp
      mountPath: /tmp
{{ if hasKey .Values.backupDaemon.storage "nfs" }}
    - name: clickhouse-backup-pvc
      mountPath: /nfsbackups
{{ end }}
{{- if and .Values.tls.enabled }}
    - name: {{ .Values.tls.certificateSecretName }}
      mountPath: /etc/clickhouse-server/certs/
      readOnly: true
{{- end }}
  imagePullPolicy: IfNotPresent
  securityContext:
    {{- include "clickhouse.globalContainerSecurityContext" . | nindent 4 }}
    {{- with .Values.backupDaemon.securityContext.container }}
    {{- toYaml . | nindent 4 -}}
    {{- end }}
{{- end }}

{{/*
DNS names used to generate SSL certificate with "Subject Alternative Name" field
*/}}
{{- define "clickhouse.certDnsNames" -}}
  {{- $dnsNames := list "localhost" "clickhouse-cluster" (printf "%s.%s" "clickhouse-cluster" .Release.Namespace)  (printf "%s.%s.svc" "clickhouse-cluster" .Release.Namespace) -}}
  {{- $dnsNames = concat $dnsNames .Values.tls.generateCerts.subjectAlternativeName.additionalDnsNames -}}
  {{- range $i := until (.Values.clickhouseCluster.replicasCount | int) -}}
  {{- $dnsNames = concat $dnsNames (list (printf "chi-%s-replicated-0-%d" $.Values.clickhouseCluster.name $i)) -}}
  {{- end -}}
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
Check if s3 storage is used for backups
*/}}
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

{{- define "clickhouse-cluster.globalContainerSecurityContext" -}}
allowPrivilegeEscalation: false
capabilities:
  drop: ["ALL"]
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
{{- if and (ne (.Values.INFRA_CLICKHOUSE_FS_GROUP	 | toString) "<nil>") .Values.global.cloudIntegrationEnabled }}
runAsUser: {{ .Values.INFRA_CLICKHOUSE_FS_GROUP }}
fsGroup: {{ .Values.INFRA_CLICKHOUSE_FS_GROUP }}
{{- end -}}
{{- end -}}

{{- define "clickhouse.storageClassName" -}}
  {{- if and (ne (.Values.STORAGE_RWO_CLASS | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.STORAGE_RWO_CLASS | toString }}
  {{- else -}}
    {{- default "" .Values.clickhouseCluster.storageClassName -}}
  {{- end -}}
{{- end -}}


{{- define "clickhouse.replicasCount" -}}
  {{- if and (ne (.Values.INFRA_CLICKHOUSE_REPLICAS | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.INFRA_CLICKHOUSE_REPLICAS | toString }}
  {{- else -}}
    {{- default "2" .Values.clickhouseCluster.replicasCount -}}
  {{- end -}}
{{- end -}}


{{- define "clickhouse.ZkHost" -}}
  {{- if and (ne (.Values.INFRA_CLICKHOUSE_ZK_HOST | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.INFRA_CLICKHOUSE_ZK_HOST | toString }}
  {{- else -}}
    {{- default "" .Values.clickhouseCluster.zookeeperHost -}}
  {{- end -}}
{{- end -}}


{{- define "clickhouse.adminPassword" -}}
  {{- if and (ne (.Values.INFRA_CLICKHOUSE_ADMIN_PASSWORD | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.INFRA_CLICKHOUSE_ADMIN_PASSWORD | toString }}
  {{- else -}}
    {{- default "clickhouse" .Values.clickhouseCluster.users.clickhouse.password -}}
  {{- end -}}
{{- end -}}


{{- define "monitoring.install" -}}
  {{- if and (ne (.Values.MONITORING_ENABLED | toString) "<nil>") .Values.global.cloudIntegrationEnabled -}}
    {{- .Values.MONITORING_ENABLED }}
  {{- else -}}
    {{- if or (eq (.Values.clickhouseCluster.serviceMonitor | toString) "true") (eq (.Values.clickhouseCluster.serviceMonitor | toString) "enable")  }}true{{ else }}false{{ end }}
  {{- end -}}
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

{{- define "find_image" -}}
  {{- $image := .default -}}
  {{ printf "%s" $image }}
{{- end -}}

{{- define "clickhouse-tests.monitoredImages" -}}
  {{- printf "deployment %s clickhouse-operator %s, " (.Values.clickhouseOperator.name) (include "find_image" (dict "SERVICE_NAME" "docker_clickhouse_operator" "vals" .Values "default" .Values.clickhouseOperator.image)) -}}
  {{- printf "deployment %s metrics-exporter %s, " (.Values.clickhouseOperator.name) (include "find_image" (dict "SERVICE_NAME" "docker_metrics_exporter" "vals" .Values "default" .Values.clickhouseOperator.metricsExporterImage)) -}}
  {{- printf "statefulset chi-%s-replicated-0-0 clickhouse-pod %s, " (.Values.clickhouseCluster.name) (include "find_image" (dict "SERVICE_NAME" "docker_ch_server" "vals" .Values "default" .Values.clickhouseCluster.image)) -}}
  {{- if eq (.Values.backupDaemon.install | toString) "yes" -}}
    {{- printf "statefulset chi-%s-replicated-0-0 clickhouse-backup %s" (.Values.clickhouseCluster.name) (include "find_image" (dict "SERVICE_NAME" "docker_ch_backup" "vals" .Values "default" .Values.backupDaemon.image)) -}}
  {{- end -}}
{{- end -}}


{{/* Kubernetes labels */}}
{{- define "kubernetes.labels" -}}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/name: {{ default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/component: "operator"
app.kubernetes.io/part-of: "clickhouse"
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/technology: "go"
{{- end -}}

{{/* Ingress/HTTPRoute labels */}}
{{- define "ingress.labels" -}}
deployment.netcracker.com/ingress-audience-type: "ops-user"
deployment.netcracker.com/ingress-type: "private-network"
{{- end -}}

{{- define "clickhouse_pre_hook.image" -}}
  {{- printf "%s" .Values.clickhouseHook.dockerImage -}}
{{- end -}}

{{- define "clickhouse_secret_monitor.image" -}}
  {{- printf "%s" .Values.clickhouseSecretMonitor.dockerImage -}}
{{- end -}}


{{- define "clickhouse_post_hook.image" -}}
  {{- printf "%s" .Values.postHook.dockerImage -}}
{{- end -}}

{{- define "clickhouse_pvc_cleanup.image" -}}
  {{- printf "%s" .Values.pvcAnnotationsCleanup.dockerImage -}}
{{- end -}}

{{- define "clickhouse.users" -}}
  {{- $len := len .Values.clickhouseCluster.users -}}
  {{- $counter := 0 -}}
  {{- range $userName, $userSpec := .Values.clickhouseCluster.users -}}
    {{- printf "%s-credentials" $userName -}}
    {{- $counter = add $counter 1 }}
    {{- if ne $counter $len }},{{- end }}
  {{- end -}}
{{- end -}}
