{
  writeShellApplication,
  coreutils,
  jq,
}:
writeShellApplication {
  name = "heartbeat-enqueue";
  runtimeInputs = [
    coreutils
    jq
  ];
  text = ''
    prompt="''${XDG_CONFIG_HOME:-$HOME/.config}/panepals/heartbeat.md"
    # The suffix preserves the prompt's trailing newlines in command substitution.
    if ! body=$(cat "$prompt" 2>/dev/null && printf '.') || [[ ''${body%.} != *[![:space:]]* ]]; then
      printf '%s\n' 'heartbeat-enqueue: prompt unavailable' >&2
      exit 1
    fi

    system_pattern='^TEMP: ?(-|-?[0-9]{1,3})C CPU: ?(-|[0-9]{1,3})% RAM: ?(-|[0-9]{1,3})% DISK: ?(-|[0-9]{1,3})%( BAT:(-|[0-9]{1,3}%))?$'
    if ! load=$(system-load 2>/dev/null) || [[ ! $load =~ $system_pattern ]]; then
      load=unavailable
    fi

    backlog=unavailable
    if [[ ''${BACKLOG_CWD:-} = /* ]] &&
      summary=$(backlog-status 2>/dev/null | jq -cse '
        def counts($fields):
          if . == null then null
          elif type == "object" and keys == ($fields | sort)
            and all(.[]; type == "number" and . >= 0 and . <= 9007199254740991 and floor == .)
          then .
          else error("invalid counts")
          end;
        if length == 1 and (.[0] | type == "object" and (
          keys == ["recent_15m", "status"]
          or (keys == ["recent_15m", "status", "team_activity"]
            and (.team_activity | type == "object" or type == "null"))
        ))
        then .[0] | {
          status: (.status | counts(["to_do", "in_progress", "in_review", "done", "other"])),
          recent_15m: (.recent_15m | counts(["updated", "new", "reached_done"]))
        }
        else error("invalid summary")
        end
      ' 2>/dev/null); then
      backlog=$summary
    fi

    printf '%s\n\n## System load\n\n%s\n\n## Backlog\n\n%s\n' "''${body%.}" "$load" "$backlog" |
      pingpals-slack enqueue
  '';
}
