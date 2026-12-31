def counts($fields):
  if . == null then null
  elif type == "object" and keys == ($fields | sort)
    and all(.[]; type == "number" and . >= 0 and . <= 9007199254740991 and floor == .)
  then .
  else error("invalid counts")
  end;
if length == 1 and (.[0] | type == "object" and keys == ["recent_15m", "status"])
then .[0] | {
  status: (.status | counts(["to_do", "in_progress", "in_review", "done", "other"])),
  recent_15m: (.recent_15m | counts(["updated", "new", "reached_done"]))
}
else error("invalid summary")
end
