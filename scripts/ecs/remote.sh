# Source from ECS publish steps. Keep the Workbench envelope out of Actions logs.
remote_exec() {
  python3 scripts/ecs/workbench-safe.py exec -i "$ECS_INSTANCE" -r cn-beijing --timeout 600 -c "$1" -o json |
    jq -er 'if .exit_code == 0 then .stdout else error("Remote command failed: " + .stderr) end'
}
