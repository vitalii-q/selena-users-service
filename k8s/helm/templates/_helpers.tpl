{{- define "users-service.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end }}

{{- define "users-service.labels" -}}
app.kubernetes.io/name: {{ include "users-service.name" . }}
app.kubernetes.io/component: application
{{- end }}
