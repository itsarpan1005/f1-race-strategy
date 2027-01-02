#!/usr/bin/env bash
# Run in Cloud Shell. Only reads Run, Scheduler and Logging metadata.
set -euo pipefail
project=chernobyl-animal-farm
region=asia-south1
job=f1-dbt-runner
opts=(--project="$project" --region="$region")
case "${1:-}" in
  previous)
    gcloud run jobs executions describe f1-dbt-runner-zjvcn "${opts[@]}" \
      --format='yaml(metadata.name,status.completionTime,status.conditions,status.succeededCount,status.failedCount)'
    ;;
  current)
    gcloud run jobs describe "$job" "${opts[@]}" \
      --format='yaml(spec.template.spec.template.spec.containers[0].image,status.latestCreatedExecution)'
    gcloud run jobs executions list --job="$job" "${opts[@]}" --limit=5 \
      --format='table(metadata.name,status.completionTime,status.succeededCount,status.failedCount)'
    gcloud scheduler jobs describe f1-dbt-schedule --location="$region" --project="$project" \
      --format='yaml(state,schedule,timeZone)'
    ;;
  logs)
    run="${2:?Pass the execution name shown by current}"
    [[ "$run" =~ ^f1-dbt-runner-[a-z0-9]+$ ]] || { echo 'Expected an f1-dbt-runner execution name.' >&2; exit 2; }
    gcloud run jobs executions describe "$run" "${opts[@]}" \
      --format='yaml(metadata.name,spec.template.spec.containers[0].image,status.completionTime,status.conditions)'
    filter="resource.type=\"cloud_run_job\" AND resource.labels.job_name=\"$job\" AND resource.labels.location=\"$region\" AND labels.\"run.googleapis.com/execution_name\"=\"$run\""
    gcloud logging read "$filter AND (SEARCH(\"ml_podium_features\") OR \"PASS=\" OR \"Completed successfully\")" \
      --freshness=90d --project="$project" --order=asc --limit=100 \
      --format='table(timestamp,textPayload,jsonPayload.message)'
    ;;
  *) echo "Usage: bash $0 previous | current | logs EXECUTION_NAME" >&2; exit 2 ;;
esac
