;;who = {{PROGRAMMER}}; if (!valid(who) || !is_player(who) || !who.programmer || typeof(who.features) != LIST)   raise(E_INVARG, "A programmer with feature support is required."); endif for f in (who.features)   if (valid(f) && `f.mcp_programmer == who && f.name == "MOO MCP Feature" ! E_PROPNF, E_PERM => 0')     raise(E_INVARG, "This programmer already has an MCP feature.");   endif endfor f = create($feature, who); f.name = "MOO MCP Feature"; set_verb = {who, "r"}; add_property(f, "mcp_programmer", who, set_verb); add_property(f, "mcp_eval_enabled", false, set_verb); add_property(f, "mcp_prototypes", [], set_verb); private = {who, ""}; add_property(f, "fixture_enabled", 0, private); add_property(f, "fixture_registry", [], private); add_property(f, "fixture_history", {}, private); add_property(f, "fixture_next", 1, private); add_property(f, "fixture_worker", 0, private); add_property(f, "fixture_busy", 0, private); add_property(f, "fixture_policy", ["ttl_minutes" -> 60, "max_minutes" -> 1440, "max_objects" -> 50, "max_active" -> 10, "history_count" -> 100], private); f.feature_ok = 1; notify(player, "MOO-MCP-INSTALL " + generate_json([ "object" -> tostr(f), "programmer" -> tostr(who)]));

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "@mcp"}, {"any", "any", "any"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:@mcp
":@mcp(STR request_json) => NONE";
"Dispatch one feature request under the attached programmer's authority.";
if (player != this.mcp_programmer || caller != player || caller_perms() != player || !player.programmer)
  return notify(player, "MOO-MCP " + generate_json(["ok" -> false, "error" -> ["code" -> "E_PERM", "message" -> "Permission denied."]]));
endif
id = "";
try
  if (length(argstr) > 8192)
    raise(E_INVARG, "Request exceeds 8192 characters.");
  endif
  request = parse_json(argstr);
  if (typeof(request) != MAP || !maphaskey(request, "id") || typeof(request["id"]) != STR || length(request["id"]) > 80)
    raise(E_INVARG, "Expected a request map with a string id.");
  endif
  id = request["id"];
  {operation, params} = {request["op"], request["params"]};
  if (typeof(operation) != STR || typeof(params) != MAP)
    raise(E_INVARG, "Expected a string operation and a parameter map.");
  endif
  result = this:dispatch(operation, params);
  response = generate_json(["id" -> id, "ok" -> true, "result" -> result], "common-subset", true);
  if (length(response) > 262144)
    raise(E_QUOTA, "Response exceeds 262144 characters; use a narrower query.");
  endif
except e (ANY)
  response = generate_json(["id" -> id, "ok" -> false, "error" -> ["code" -> toliteral(e[1]), "message" -> e[2]]], "common-subset", true);
endtry
notify(player, "MOO-MCP " + response);
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "dispatch"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:dispatch
":dispatch(STR operation, MAP params) => ANY";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{op, params} = args;
fixtures = ["create_fixture" -> "create", "add_fixture_objects" -> "add", "register_fixture_objects" -> "register", "inspect_fixture" -> "inspect", "list_fixtures" -> "list", "extend_fixture" -> "extend", "untrack_fixture_object" -> "untrack", "cleanup_fixture" -> "cleanup"];
if (op == "hello")
  ops = {"hello", "compare_objects", "verb_data_batch", "object_data_batch", "verb-data", "verbs-json", "props-json", "show-json", "contents", "location", "cored_json", "defines_verb_json", "defines_prop_json", "search-json", "run_moo_code_search", "prop-search"};
  if (this.fixture_enabled)
    ops = {@ops, @mapkeys(fixtures)};
  endif
  if (this.mcp_eval_enabled)
    ops = {@ops, "run_moo_eval"};
  endif
  return ["protocol" -> 1, "server" -> server_version(), "feature" -> tostr(this), "programmer" -> tostr(player), "operations" -> ops, "regex" -> `!!function_info("pcre_match") ! E_INVARG => false'];
elseif (maphaskey(fixtures, op))
  return this:fixture_request(fixtures[op], params);
elseif (op == "compare_objects")
  return this:comparison_page(params);
elseif (op in {"verb_data_batch", "object_data_batch"})
  return this:inspection_batch(op, params);
elseif (op in {"defines_verb_json", "defines_prop_json", "search-json", "run_moo_code_search", "prop-search"})
  return this:search(op, params);
elseif (op == "cored_json")
  return this:corerefs(`params["arg"] ! E_RANGE => ""');
elseif (op == "run_moo_eval" && this.mcp_eval_enabled)
  {ok, value} = eval(params["code"]);
  return ["compiled" -> !!ok, "value" -> this:json_value(value)];
elseif (!(op in {"verb-data", "verbs-json", "props-json", "show-json", "contents", "location"}))
  raise(E_INVARG, "Unknown or disabled operation.");
endif
object = this:resolve_object(params["object"]);
if (op == "verb-data")
  return this:verb_data(object, params["verb"], `params["mode"] ! E_RANGE => "resolved"');
elseif (op == "verbs-json")
  result = {};
  names = verbs(object);
  for slot in [1..length(names)]
    result = {@result, this:verb_metadata(object, slot)};
  endfor
  return ["object" -> this:object_summary(object), "verbs" -> result];
elseif (op == "props-json")
  return ["object" -> this:object_summary(object), "props" -> this:property_rows(object)];
elseif (op == "show-json")
  return ["object" -> this:object_summary(object), "contents" -> this:list_contents(object), "ancestors" -> this:json_value(ancestors(object)), "props" -> this:property_rows(object, true, `params["property"] ! E_RANGE => ""')];
elseif (op == "contents")
  return ["object" -> this:object_summary(object), "contents" -> this:list_contents(object)];
else
  chain = {};
  loc = object.location;
  while (valid(loc) && !(loc in chain))
    chain = {@chain, loc};
    loc = loc.location;
  endwhile
  rows = {};
  for loc in (chain)
    rows = {@rows, this:object_summary(loc)};
  endfor
  return ["object" -> this:object_summary(object), "location" -> rows];
endif
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "resolve_object"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:resolve_object
":resolve_object(STR reference) => OBJ";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{reference} = args;
if (typeof(reference) != STR || length(reference) < 2)
  raise(E_INVARG, "Expected #number or a system object reference.");
elseif (reference[1] == "$")
  object = #0.(reference[2..$]);
elseif (reference[1] == "#" && match(reference[2..$], "^[0-9]+$"))
  object = toobj(reference);
else
  raise(E_INVARG, "Expected #number or a system object reference.");
endif
if (typeof(object) != OBJ || !valid(object))
  raise(E_INVARG, "Expected a valid numbered object.");
endif
return object;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "object_summary"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:object_summary
":object_summary(OBJ object) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object} = args;
return ["object" -> tostr(object), "id" -> toint(object), "name" -> object.name, "owner" -> tostr(object.owner), "parents" -> this:json_value(parents(object)), "location" -> tostr(object.location), "flags" -> ["player" -> !!is_player(object), "programmer" -> !!object.programmer, "wizard" -> !!object.wizard, "r" -> !!object.r, "w" -> !!object.w, "f" -> !!object.f]];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "list_contents"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:list_contents
":list_contents(OBJ object) => LIST";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object} = args;
rows = {};
for item in (object.contents)
  if (valid(item))
    rows = {@rows, this:object_summary(item)};
  endif
endfor
return rows;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "verb_metadata"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:verb_metadata
":verb_metadata(OBJ object, INT slot) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object, slot} = args;
{owner, perms, names} = verb_info(object, slot);
return ["verb_index" -> slot, "owner" -> tostr(owner), "perms" -> perms, "names" -> explode(names, " "), "args" -> verb_args(object, slot)];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "verb_data"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:verb_data
":verb_data(OBJ object, STR|INT selector, STR mode) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object, selector, mode} = args;
definer = object;
slot = selector;
resolved = 0;
if (typeof(selector) == STR)
  if (mode == "resolved")
    resolved = respond_to(object, selector);
    if (resolved == 1)
      raise(E_PERM, "Callable verb metadata is unreadable.");
    elseif (resolved)
      {definer, aliases} = resolved;
    endif
  elseif (mode != "local")
    raise(E_INVARG, "Expected local or resolved verb lookup.");
  endif
  matches = {};
  names = verbs(definer);
  for i in [1..length(names)]
    if (typeof(resolved) == LIST ? equal(names[i], aliases) && index(verb_info(definer, i)[2], "x") | selector in explode(names[i], " "))
      matches = {@matches, i};
    endif
  endfor
  if (!matches)
    raise(E_VERBNF, "Verb not found. Use a local slot for a wildcard or noncallable definition.");
  elseif (length(matches) > 1)
    raise(E_INVARG, "Ambiguous verb selector. Use a local slot.");
  endif
  slot = matches[1];
elseif (typeof(selector) != INT || selector < 1)
  raise(E_INVARG, "Expected a verb name or a positive local slot.");
endif
data = this:verb_metadata(definer, slot);
source = verb_code(definer, slot, false, true);
data["query_object"] = this:object_summary(object);
data["defined_on"] = this:object_summary(definer);
data["source"] = ["code_lines" -> source, "line_count" -> length(source)];
return data;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "property_rows"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:property_rows
":property_rows(OBJ object, ?BOOL values=false, ?STR property_name) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object, ?values = false, ?property_name = ""} = args;
rows = [];
if (property_name)
  names = {property_name};
else
  names = {};
  for defining in ({object, @ancestors(object)})
    for name in (`properties(defining) ! E_PERM => {}')
      names = setadd(names, name);
    endfor
  endfor
endif
direct = `properties(object) ! E_PERM => {}';
for name in (names)
  try
    {owner, perms} = property_info(object, name);
    row = ["owner" -> tostr(owner), "permissions" -> perms, "clear" -> !!is_clear_property(object, name), "local" -> !!(name in direct)];
    if (values)
      row["value"] = this:json_value(object.(name));
    endif
    rows[name] = row;
  except (E_PERM)
    rows[name] = ["error" -> "E_PERM"];
  endtry
endfor
return rows;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "corerefs"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:corerefs
":corerefs(STR query) => LIST";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{query} = args;
target = #-1;
if (query && query[1] == "#")
  target = this:resolve_object(query);
endif
refs = {};
for name in (properties(#0))
  value = `#0.(name) ! E_PERM => #-1';
  if (typeof(value) == OBJ && valid(value) && (valid(target) ? value == target | !query || index("$" + name, query)))
    refs = {@refs, ["reference" -> "$" + name, "object" -> tostr(value)]};
  endif
endfor
return refs;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "json_value"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:json_value
":json_value(ANY value, ?INT depth=0) => ANY";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{value, ?depth = 0} = args;
kind = typeof(value);
if (depth >= 20)
  return ["type" -> "truncated"];
elseif (kind == OBJ || kind == ERR)
  return toliteral(value);
elseif (kind == WAIF || kind == ANON)
  return ["type" -> kind == WAIF ? "waif" | "anonymous"];
elseif (kind == LIST)
  result = {};
  for item in (value)
    result = {@result, this:json_value(item, depth + 1)};
  endfor
  return result;
elseif (kind == MAP)
  entries = {};
  result = [];
  string_keys = true;
  for item, key in (value)
    item = this:json_value(item, depth + 1);
    if (typeof(key) == STR)
      result[key] = item;
    else
      string_keys = false;
    endif
    entries = {@entries, {this:json_value(key, depth + 1), item}};
  endfor
  return string_keys ? result | ["type" -> "map", "entries" -> entries];
endif
return value;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "search"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:search
":search(STR operation, MAP params) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{op, params} = args;
limit = `params["limit"] ! E_RANGE => 50';
cursor = `params["cursor"] ! E_RANGE => 0';
offset = `params["offset"] ! E_RANGE => 0';
scope = `params["scope"] ! E_RANGE => ""';
recursive = `params["include_descendants"] ! E_RANGE => false';
count_only = `params["count_only"] ! E_RANGE => false';
pattern = `params["pattern"] ! E_RANGE => ""';
regex = `params["match_type"] ! E_RANGE => "simple"';
type = `params["type"] ! E_RANGE => "objects"';
if (typeof(limit) != INT || limit < 1 || limit > 200 || typeof(cursor) != INT || cursor < 0 || typeof(offset) != INT || offset < 0 || (offset && count_only) || typeof(pattern) != STR || length(pattern) > 512 || !(regex in {"simple", "regex"}))
  raise(E_INVARG, "Invalid scan arguments.");
endif
if (regex == "regex")
  if (!`function_info("pcre_match") ! E_INVARG => 0')
    raise(E_INVARG, "Regex is unavailable on this server.");
  endif
  pcre_match("", pattern);
endif
if (op != "search-json" && !pattern)
  raise(E_INVARG, "A nonempty pattern is required.");
elseif (op == "prop-search" && !scope)
  raise(E_INVARG, "Property search requires a scope.");
endif
root = scope ? this:resolve_object(scope) | #-1;
named = `params["name"] ! E_RANGE => ""';
parent_ref = `params["parent"] ! E_RANGE => ""';
location_ref = `params["location"] ! E_RANGE => ""';
ancestor = parent_ref ? this:resolve_object(parent_ref) | #-1;
place = location_ref && location_ref != "#-1" ? this:resolve_object(location_ref) | #-1;
if (!(type in {"objects", "things", "players", "players-all"}) && !(type in {"rooms", "exits"} && maphaskey(this.mcp_prototypes, type)))
  raise(E_INVARG, "Unsupported object search type.");
endif
prototype = `this.mcp_prototypes[type] ! E_RANGE => #-1';
results = {};
matches = 0;
scanned = 0;
last = scope && !recursive ? toint(root) | toint(max_object());
start = scope && !recursive ? max(cursor, toint(root)) | cursor;
stop = min(last, start + 511);
next_cursor = start;
next_offset = 0;
for number in [start..stop]
  next_cursor = number + 1;
  object = toobj(number);
  if (!valid(object) || valid(root) && object != root && !isa(object, root))
    continue;
  endif
  if (ticks_left() < 5000 || seconds_left() < 2)
    suspend(0);
  endif
  scanned = scanned + 1;
  hits = {};
  seen_hits = 0;
  skip_hits = number == cursor ? offset | 0;
  try
    if (op == "search-json")
      if ((!named || index(object.name, named)) && (!parent_ref || isa(object, ancestor)) && (!location_ref || object.location == place) && (!(type in {"players", "players-all"}) || is_player(object)) && (!valid(prototype) || isa(object, prototype)))
        hits = {this:object_summary(object)};
      endif
    elseif (op == "defines_prop_json")
      if (pattern in properties(object))
        property_info(object, pattern);
        hits = {this:object_summary(object)};
      endif
    elseif (op == "defines_verb_json")
      verb_info(object, pattern);
      hits = {this:object_summary(object)};
    elseif (op == "run_moo_code_search")
      names = verbs(object);
      for slot in [1..length(names)]
        lines = `verb_code(object, slot, false, true) ! E_PERM, E_VERBNF => {}';
        for line in [1..length(lines)]
          if (ticks_left() < 5000 || seconds_left() < 2)
            suspend(0);
          endif
          if (this:matches(lines[line], pattern, regex))
            seen_hits = seen_hits + 1;
          else
            continue;
          endif
          if (!count_only && seen_hits > skip_hits)
            hits = {@hits, ["object" -> tostr(object), "verb" -> names[slot], "verb_index" -> slot, "line" -> line, "source_line" -> lines[line], "before_line" -> `lines[line - 1] ! E_RANGE => ""', "after_line" -> `lines[line + 1] ! E_RANGE => ""']};
          endif
          if (!count_only && length(hits) + matches >= limit)
            break slot;
          endif
        endfor
      endfor
    else
      for name in (properties(object))
        try
          value = toliteral(object.(name));
          if (this:matches(value, pattern, regex))
            seen_hits = seen_hits + 1;
            if (!count_only && seen_hits > skip_hits)
              hits = {@hits, ["object" -> tostr(object), "property_name" -> name, "value" -> value[1..min(200, $)], "truncated" -> length(value) > 200]};
            endif
          endif
        except (E_PERM, E_PROPNF)
        endtry
        if (!count_only && length(hits) + matches >= limit)
          break;
        endif
      endfor
    endif
  except (E_PERM, E_VERBNF, E_INVARG)
  endtry
  matches = matches + (count_only && op in {"run_moo_code_search", "prop-search"} ? seen_hits | length(hits));
  if (!count_only)
    results = {@results, @hits};
    if (matches >= limit)
      if (op in {"run_moo_code_search", "prop-search"})
        next_cursor = number;
        next_offset = skip_hits + length(hits);
      endif
      break;
    endif
  endif
endfor
return ["results" -> results, "meta" -> ["scanned_object_count" -> scanned, "total_matches" -> matches, "next_cursor" -> next_cursor <= last ? next_cursor | -1, "next_offset" -> next_offset, "truncated" -> next_cursor <= last]];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "matches"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:matches
":matches(STR value, STR pattern, STR match_type) => BOOL";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{value, pattern, kind} = args;
return kind == "regex" ? !!pcre_match(value, pattern) | !!index(value, pattern);
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "validate_inspection_request"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:validate_inspection_request
":validate_inspection_request(MAP request, BOOL verb_batch) => LIST";
"Validate the request and return the ordered list of targets.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{request, verb_batch} = args;
field = verb_batch ? "targets" | "objects";
flags = verb_batch ? {"include_source", "include_metadata"} | {"include_values", "include_ancestors", "include_verbs", "include_contents"};
bounds = verb_batch ? {"start_line", "end_line"} | {"verb_start", "contents_start"};
if (typeof(request) != MAP || !maphaskey(request, field) || typeof(targets = request[field]) != LIST || !targets || length(targets) > 20)
  raise(E_INVARG, tostr("Provide 1 to 20 entries in ", field, "."));
endif
for value, key in (request)
  if (key == field)
    continue;
  elseif (key in flags)
    if (typeof(value) != BOOL)
      raise(E_INVARG, tostr("Expected true or false for ", key, "."));
    endif
  elseif (key in bounds)
    if (typeof(value) != INT || value < 1 || value > 1000000)
      raise(E_INVARG, tostr("Use a number from 1 to 1000000 for ", key, "."));
    endif
  elseif (key == "offset")
    if (typeof(value) != INT || value < 0 || value >= length(targets))
      raise(E_INVARG, "Offset must identify a target starting at zero.");
    endif
  elseif (key == "max_bytes")
    if (typeof(value) != INT || value < 1024 || value > 49152)
      raise(E_INVARG, "Use a response limit from 1024 to 49152 bytes.");
    endif
  elseif (!verb_batch && key == "properties")
    if (typeof(value) != LIST || length(value) > 64)
      raise(E_INVARG, "Provide a list of up to 64 property names.");
    endif
    for name in (value)
      if (typeof(name) != STR || !name || length(name) > 128)
        raise(E_INVARG, "Use property names from 1 to 128 characters.");
      endif
    endfor
  else
    raise(E_INVARG, tostr("Unknown batch option ", key, "."));
  endif
endfor
if (`request["start_line"] ! E_RANGE => 1' > `request["end_line"] ! E_RANGE => 1000000')
  raise(E_INVARG, "The end line must be at or after the start line.");
endif
return targets;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "inspection_properties"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:inspection_properties
":inspection_properties(OBJ object, LIST names, ?BOOL values=true, ?BOOL native=false, ?BOOL fixture=false) => MAP";
"Inspect selected properties and follow clear values through their actual parent chain.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object, names, ?values = true, ?native = false, ?fixture = false} = args;
rows = [];
if (!names)
  return rows;
endif
for name in (names)
  if (ticks_left() < 5000 || seconds_left() < 2)
    suspend(0);
  endif
  try
    if (name in {"name", "r", "w", "f", "programmer", "wizard", "owner", "location", "contents"})
      row = ["defined_on" -> "builtin", "value_from" -> object, "clear" -> false];
    else
      {owner, perms} = property_info(object, name);
      row = ["owner" -> owner, "permissions" -> perms, "clear" -> is_clear_property(object, name) ? true | false];
      "Follow the first parent carrying the property, even after finding an override.";
      try
        origin = object;
        while (1)
          if (ticks_left() < 5000 || seconds_left() < 2)
            suspend(0);
          endif
          if (!maphaskey(row, "value_from") && !is_clear_property(origin, name))
            row["value_from"] = origin;
          endif
          next = #-1;
          for base in (parents(origin))
            if (`property_info(base, name) ! E_PROPNF => 0')
              next = base;
              break;
            endif
          endfor
          if (!valid(next))
            row["defined_on"] = origin;
            break;
          endif
          origin = next;
        endwhile
      except (E_PERM)
        if (!fixture)
          raise(E_PERM);
        endif
        row["ancestry_error"] = "E_PERM";
      endtry
    endif
    if (values)
      value = object.(name);
      if (fixture && value_bytes(value) <= 4096)
        value = this:fixture_normalize(value);
      endif
      kind = typeof(value);
      if (kind == WAIF || kind == ANON)
        row["type"] = kind == WAIF ? "waif" | "anonymous";
        row["value_error"] = "opaque";
      elseif (value_bytes(value) > (fixture ? 4096 | 65536))
        row["value_error"] = "too_large";
      elseif (kind == LIST || kind == MAP)
        "Retain object, error and non-string key types inside collections.";
        row["type"] = kind == LIST ? "list" | "map";
        if (native)
          row["value"] = value;
        else
          row["encoding"] = "embedded-types";
          row["value"] = `parse_json(generate_json(value, "embedded-types", true)) ! ANY => E_INVARG';
          if (typeof(row["value"]) == ERR)
            row = mapdelete(row, "value");
            row["value_error"] = "unsupported_collection";
          endif
        endif
      else
        row["type"] = ([OBJ -> "object", ERR -> "error", STR -> "string", INT -> "integer", FLOAT -> "float", BOOL -> "boolean"])[kind];
        row["value"] = value;
      endif
    endif
    rows[name] = row;
  except e (E_PROPNF, E_PERM, E_INVARG)
    rows[name] = ["error" -> toliteral(e[1])];
  endtry
endfor
return rows;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "batch_object"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:batch_object
":batch_object(OBJ object, MAP options) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object, options} = args;
data = this:object_summary(object);
if (`options["include_ancestors"] ! E_RANGE => false')
  data["ancestors"] = ancestors(object);
endif
names = `options["properties"] ! E_RANGE => {}';
data["props"] = this:inspection_properties(object, names, `options["include_values"] ! E_RANGE => true');
if (`options["include_verbs"] ! E_RANGE => false')
  inventory = verbs(object);
  start = `options["verb_start"] ! E_RANGE => 1';
  stop = min(length(inventory), start + 99);
  rows = {};
  for slot in [start..stop]
    if (ticks_left() < 5000 || seconds_left() < 2)
      suspend(0);
    endif
    rows = {@rows, this:verb_metadata(object, slot)};
  endfor
  data["verbs"] = rows;
  data["verb_count"] = length(inventory);
  data["next_verb_start"] = stop < length(inventory) ? stop + 1 | 0;
endif
if (`options["include_contents"] ! E_RANGE => false')
  items = object.contents;
  start = `options["contents_start"] ! E_RANGE => 1';
  stop = min(length(items), start + 99);
  data["contents"] = start > stop ? {} | items[start..stop];
  data["contents_count"] = length(items);
  data["next_contents_start"] = stop < length(items) ? stop + 1 | 0;
endif
return data;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "batch_verb"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:batch_verb
":batch_verb(OBJ object, STR selector, MAP options) => MAP";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{object, selector, options} = args;
data = this:verb_data(object, selector, "resolved");
if (!`options["include_metadata"] ! E_RANGE => true')
  data = ["defined_on" -> ["object" -> data["defined_on"]["object"]], "names" -> data["names"], "verb_index" -> data["verb_index"], "source" -> data["source"]];
endif
lines = data["source"]["code_lines"];
if (`options["include_source"] ! E_RANGE => true')
  first = `options["start_line"] ! E_RANGE => 1';
  last = min(length(lines), `options["end_line"] ! E_RANGE => length(lines)');
  data["source"]["code_lines"] = first > last ? {} | lines[first..last];
else
  data["source"] = mapdelete(data["source"], "code_lines");
endif
return data;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "inspection_batch"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:inspection_batch
":inspection_batch(STR op, MAP request) => MAP";
"Inspect a bounded page of targets, isolating failures and preserving input order.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{op, request} = args;
verb_batch = op == "verb_data_batch";
targets = this:validate_inspection_request(request, verb_batch);
limit = `request["max_bytes"] ! E_RANGE => 49152';
offset = `request["offset"] ! E_RANGE => 0';
page = ["requested" -> length(targets), "offset" -> offset, "successful" -> 0, "failed" -> 0, "next_offset" -> -1, "truncated" -> false, "results" -> {}];
"Reserve space for the prefix, counters, separators and continuation fields.";
used = length(generate_json(page, "common-subset", true)) + 128;
for i in [offset + 1..length(targets)]
  if (ticks_left() < 5000 || seconds_left() < 2)
    suspend(0);
  endif
  target = targets[i];
  row = ["index" -> i - 1];
  try
    if (typeof(target) != STR || !target || length(target) > 256)
      raise(E_INVARG, "Use a target string of 1 to 256 characters.");
    endif
    row["target"] = target;
    if (verb_batch)
      if (!(colon = index(target, ":")) || colon == 1 || colon == length(target))
        raise(E_INVARG, "Expected object:verb or object::verb.");
      endif
      ref = target[1..colon - 1];
      selector = target[colon + 1..$];
      is_waif = selector[1] == ":";
      name = is_waif ? selector[2..$] | selector;
      if (length(name) >= 2 && name[1] == "\"" && name[$] == "\"")
        name = name[2..$ - 1];
      endif
      selector = is_waif ? ":" + name | name;
      if (!name || index(name, ":") || index(name, " ") || index(name, "\""))
        raise(E_INVARG, "Supply one verb name.");
      endif
    else
      ref = target;
    endif
    object = this:resolve_object(ref);
    row["data"] = verb_batch ? this:batch_verb(object, selector, request) | this:batch_object(object, request);
    size = length(generate_json(row, "common-subset", true));
  except e (ANY)
    row = `mapdelete(row, "data") ! E_RANGE => row';
    row["error"] = toliteral(e[1]);
    row["message"] = e[1] == E_INVARG ? e[2] | tostr(e[1]);
    size = length(generate_json(row, "common-subset", true));
  endtry
  if (used + size > limit)
    if (page["results"])
      page["truncated"] = true;
      page["next_offset"] = i - 1;
      break;
    endif
    row = ["index" -> i - 1, "error" -> "item_too_large", "message" -> "Request fewer lines or properties, or increase max_bytes."];
    size = length(generate_json(row));
  endif
  used = used + size;
  count = maphaskey(row, "error") ? "failed" | "successful";
  page[count] = page[count] + 1;
  page["results"] = {@page["results"], row};
endfor
return page;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "compare_properties"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:compare_properties
":compare_properties(OBJ first, OBJ second, ?MAP options=[]) => MAP";
"Compare selected properties or the union of readable definitions, keeping unknown values separate from matches.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{first, second, ?options = []} = args;
if (typeof(options) != MAP)
  raise(E_INVARG, "Expected a map of comparison options.");
endif
names = {};
for option, key in (options)
  if (key == "properties")
    if (typeof(option) != LIST)
      raise(E_INVARG, "Supply property names as a list.");
    endif
    for name in (option)
      if (typeof(name) != STR || !name)
        raise(E_INVARG, "Supply non-empty property names.");
      endif
      names = setadd(names, name);
    endfor
  elseif (!(key in {"compare_clear", "compare_owners", "compare_permissions", "include_values", "differences_only"}) || typeof(option) != BOOL)
    raise(E_INVARG, tostr("Unknown comparison option or invalid boolean for ", key, "."));
  endif
endfor
targets = {first, second};
for object in (targets)
  if (typeof(object) != OBJ || !valid(object))
    raise(E_INVARG, "Choose two valid objects.");
  elseif (!player.programmer || !(player.wizard || player == object.owner || object.r))
    raise(E_PERM, tostr("You cannot inspect ", object, "."));
  endif
endfor
if (!names)
  bases = {first, @ancestors(first)};
  for base in ({second, @ancestors(second)})
    bases = setadd(bases, base);
  endfor
  for base in (bases)
    try
      defined = properties(base);
    except (E_PERM)
      raise(E_PERM, tostr("Cannot list properties on ", base, ". Specify property names to compare."));
    endtry
    for name in (defined)
      if (ticks_left() < 5000 || seconds_left() < 2)
        suspend(0);
      endif
      names = setadd(names, name);
    endfor
  endfor
endif
fields = {};
if (`options["compare_clear"] ! E_RANGE => true')
  fields = {"clear"};
endif
if (`options["compare_owners"] ! E_RANGE => false')
  fields = {@fields, "owner"};
endif
if (`options["compare_permissions"] ! E_RANGE => false')
  fields = {@fields, "permissions"};
endif
include_values = `options["include_values"] ! E_RANGE => true';
differences_only = `options["differences_only"] ! E_RANGE => true';
first_props = this:inspection_properties(first, names, true, true);
second_props = this:inspection_properties(second, names, true, true);
rows = [];
different = 0;
unknown = 0;
for name in (names)
  if (ticks_left() < 5000 || seconds_left() < 2)
    suspend(0);
  endif
  left = first_props[name];
  right = second_props[name];
  changes = {};
  left_error = `left["error"] ! E_RANGE => ""';
  right_error = `right["error"] ! E_RANGE => ""';
  if (left_error == "E_PROPNF" && !right_error)
    changes = {"only_second"};
  elseif (right_error == "E_PROPNF" && !left_error)
    changes = {"only_first"};
  elseif (left_error || right_error)
    changes = {"unknown"};
  else
    if (maphaskey(left, "value_error") || maphaskey(right, "value_error"))
      changes = {"unknown"};
    elseif (left["type"] != right["type"])
      changes = {"type"};
    elseif (!equal(left["value"], right["value"]))
      changes = {"value"};
    elseif (left["type"] in {"list", "map"} && !equal(toliteral(left["value"]), toliteral(right["value"])))
      "Native equality treats nested true and 1 as equal.";
      changes = {"value"};
    endif
    for field in (fields)
      if (maphaskey(left, field) && left[field] != right[field])
        changes = {@changes, field};
      endif
    endfor
  endif
  if ("unknown" in changes)
    unknown = unknown + 1;
  elseif (changes)
    different = different + 1;
  elseif (differences_only)
    continue;
  endif
  if (!include_values)
    if (maphaskey(left, "value"))
      left = mapdelete(left, "value");
    endif
    if (maphaskey(right, "value"))
      right = mapdelete(right, "value");
    endif
  endif
  rows[name] = ["changes" -> changes, "first" -> left, "second" -> right];
endfor
for i in [1..2]
  object = targets[i];
  if (!valid(object))
    raise(E_INVARG, "An object changed during comparison. Please try again.");
  endif
endfor
return ["first" -> first, "second" -> second, "compared" -> length(names), "different" -> different, "unknown" -> unknown, "properties" -> rows];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "comparison_page"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:comparison_page
":comparison_page(MAP request) => MAP";
"Compare properties and page the filtered results in property name order.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer)
  raise(E_PERM);
endif
{request} = args;
refs = `request["objects"] ! E_RANGE => {}';
if (typeof(refs) != LIST || !(length(refs) in {1, 2}))
  raise(E_INVARG, "Provide one object to compare with its parent or two objects.");
endif
for value, key in (request)
  if (key == "objects")
    continue;
  elseif (key in {"include_metadata", "include_values", "differences_only", "ignore_same_value"})
    if (typeof(value) != BOOL)
      raise(E_INVARG, tostr("Expected true or false for ", key, "."));
    endif
  elseif (key == "properties")
    if (typeof(value) != LIST || !value || length(value) > 64)
      raise(E_INVARG, "Select 1 to 64 properties or omit properties to compare all.");
    endif
    for name in (value)
      if (typeof(name) != STR || !name || length(name) > 128)
        raise(E_INVARG, "Use property names of 1 to 128 characters.");
      endif
    endfor
  elseif (key == "offset")
    if (typeof(value) != INT || value < 0)
      raise(E_INVARG, "Expected a nonnegative offset.");
    endif
  elseif (key == "max_bytes")
    if (typeof(value) != INT || value < 1024 || value > 49152)
      raise(E_INVARG, "Use a response limit from 1024 to 49152 bytes.");
    endif
  else
    raise(E_INVARG, tostr("Unknown comparison option ", key, "."));
  endif
endfor
targets = {};
for ref in (refs)
  if (typeof(ref) != STR || length(ref) > 256)
    raise(E_INVARG, "Expected a numbered object or system reference.");
  endif
  targets = {@targets, this:resolve_object(ref)};
endfor
if (length(targets) == 1)
  targets = {@targets, parent(targets[1])};
endif
metadata = `request["include_metadata"] ! E_RANGE => false';
ignore_same = `request["ignore_same_value"] ! E_RANGE => false';
differences_only = `request["differences_only"] ! E_RANGE => true';
if (ignore_same && !differences_only)
  raise(E_INVARG, "Use differences_only=true with ignore_same_value.");
endif
options = ["properties" -> `request["properties"] ! E_RANGE => {}', "include_values" -> `request["include_values"] ! E_RANGE => true', "differences_only" -> differences_only, "compare_clear" -> ignore_same ? false | true];
if (metadata && !ignore_same)
  options["compare_owners"] = true;
  options["compare_permissions"] = true;
endif
page = this:compare_properties(@targets, options);
rows = page["properties"];
page = mapdelete(page, "properties");
names = mapkeys(rows);
offset = `request["offset"] ! E_RANGE => 0';
limit = `request["max_bytes"] ! E_RANGE => 49152';
if (offset && offset >= length(names))
  raise(E_INVARG, "Offset is beyond the comparison results.");
endif
page["offset"] = offset;
page["total"] = length(names);
page["results"] = {};
page["truncated"] = false;
page["next_offset"] = -1;
"Reserve space for the request id, transport envelope and continuation fields.";
used = length(generate_json(page, "common-subset", true)) + 160;
for i in [offset + 1..length(names)]
  if (ticks_left() < 5000 || seconds_left() < 2)
    suspend(0);
  endif
  name = names[i];
  row = rows[name];
  row["name"] = name;
  for side in ({"first", "second"})
    prop = row[side];
    if (!metadata && maphaskey(prop, "owner"))
      prop = mapdelete(mapdelete(prop, "owner"), "permissions");
    endif
    if (maphaskey(prop, "value") && prop["type"] in {"list", "map"})
      try
        prop["value"] = parse_json(generate_json(prop["value"], "embedded-types", true));
        prop["encoding"] = "embedded-types";
      except (E_INVARG, E_QUOTA, E_TYPE)
        prop = mapdelete(prop, "value");
        prop["value_error"] = "unsupported_collection";
      endtry
    endif
    row[side] = prop;
  endfor
  size = length(generate_json(row, "common-subset", true)) + 1;
  if (used + size > limit)
    if (page["results"])
      page["truncated"] = true;
      page["next_offset"] = i - 1;
      break;
    endif
    row = ["name" -> name, "error" -> "item_too_large", "changes" -> row["changes"]];
    size = length(generate_json(row, "common-subset", true)) + 1;
    if (used + size > limit)
      row = ["index" -> i - 1, "error" -> "item_too_large", "changes" -> row["changes"]];
      size = length(generate_json(row, "common-subset", true)) + 1;
    endif
  endif
  used = used + size;
  page["results"] = {@page["results"], row};
endfor
return page;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_request"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_request
":fixture_request(STR operation, MAP params) => MAP";
"Serialize mutations across callbacks and keep one expiry task while groups exist.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{op, r} = args;
if (maphaskey(r, "operation"))
  raise(E_INVARG);
endif
encoded = generate_json(r, "common-subset", true);
"Reject raw controls in values and keys before persisting the request. Skip escaped backslashes.";
encoded = strsub(encoded, "\\\\", "");
if (match(encoded, "\\[nrtbf]") || match(encoded, "\\u00[01][0-9a-f]"))
  raise(E_INVARG, "Use single-line fixture values without control characters.");
endif
this:fixture_lock();
try
  if (op in {"create", "extend"} || this.fixture_registry)
    this:fixture_schedule();
  endif
  r["operation"] = op;
  return this:fixture_dispatch(r);
finally
  this.fixture_busy = 0;
endtry
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_lock"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_lock
":fixture_lock() => NONE";
"Only a queued task can still be holding the lock between commands.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
if (this.fixture_busy)
  for t in (queued_tasks())
    if (t[1] == this.fixture_busy)
      raise(E_INVARG, "Fixture manager busy. Inspect again shortly.");
    endif
  endfor
endif
this.fixture_busy = task_id();
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_schedule"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_schedule
":fixture_schedule() => NONE";
"A checkpoint preserves forked tasks. Replace a lost worker on create or extend.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
if (this.fixture_worker)
  for t in (queued_tasks())
    if (t[1] == this.fixture_worker && t[6] == this && t[7] == "fixture_schedule")
      return;
    endif
  endfor
endif
fork worker (60)
  while (this.fixture_enabled && this.fixture_worker == task_id() && player == this.mcp_programmer && player.programmer)
    this:fixture_expire();
    if (!this.fixture_registry)
      break;
    endif
    suspend(60);
  endwhile
  if (this.fixture_worker == task_id())
    this.fixture_worker = 0;
  endif
endfork
this.fixture_worker = worker;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_expire"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_expire
":fixture_expire() => NONE";
"Try up to three groups each minute. Blocked attempts need manual recovery.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
try
  this:fixture_lock();
except (E_INVARG)
  return;
endtry
try
  count = 0;
  for f, key in (this.fixture_registry)
    if (f["expires_at"] <= time() && !maphaskey(f, "expired_attempt"))
      this:fixture_cleanup(key, false);
      if (maphaskey(this.fixture_registry, key))
        this.fixture_registry[key]["expired_attempt"] = time();
      endif
      count = count + 1;
    endif
    if (count >= 3)
      break;
    endif
  endfor
finally
  this.fixture_busy = 0;
endtry
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_dispatch"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_dispatch
":fixture_dispatch(MAP request) => MAP";
"Resolve only live fixture identifiers or names, and validate operation-specific arguments.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{r} = args;
op = `r["operation"] ! E_RANGE => ""';
allowed = ["list" -> {"history"}, "inspect" -> {"fixture_id", "include_properties"}, "create" -> {"name", "description", "objects", "ttl_minutes"}, "add" -> {"fixture_id", "objects"}, "register" -> {"fixture_id", "objects"}, "untrack" -> {"fixture_id", "member"}, "extend" -> {"fixture_id", "ttl_minutes"}, "cleanup" -> {"fixture_id", "preview"}];
if (typeof(op) != STR || !maphaskey(allowed, op))
  raise(E_INVARG, "Unknown fixture operation.");
endif
for value, field in (r)
  if (!(field in {"operation", @allowed[op]}))
    raise(E_INVARG, "Unexpected option " + field);
  elseif (field in {"history", "preview"} && typeof(value) != BOOL)
    raise(E_INVARG, "Use true or false.");
  elseif (field == "objects" && typeof(value) != LIST)
    raise(E_INVARG, "Expected a list of objects.");
  endif
endfor
history = {};
for report in (this.fixture_history)
  if (report["completed_at"] + 86400 > time())
    history = {@history, report};
  endif
endfor
this.fixture_history = history;
policy = this.fixture_policy;
minutes = `r["ttl_minutes"] ! E_RANGE => policy["ttl_minutes"]';
if (typeof(minutes) != INT || minutes < 1 || minutes > policy["max_minutes"])
  raise(E_INVARG, tostr("Use 1 to ", policy["max_minutes"], " minutes."));
elseif (op == "extend" && !maphaskey(r, "ttl_minutes"))
  raise(E_INVARG, "Supply ttl_minutes.");
elseif (op == "list")
  return this:fixture_list(player, `r["history"] ! E_RANGE => false');
elseif (op == "create")
  return this:fixture_open(r, minutes);
endif
wanted = `r["fixture_id"] ! E_RANGE => ""';
for f, key in (this.fixture_registry)
  if ((key == wanted || f["name"] == wanted) && player == f["owner"])
    return this:fixture_action(f, op, r, minutes);
  endif
endfor
raise(E_INVARG, "No matching active fixture.");
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_list"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_list
":fixture_list(OBJ actor, BOOL history) => MAP";
"List owned workspaces and optional recent cleanup receipts.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{actor, history} = args;
active = done = {};
for f in (mapvalues(this.fixture_registry))
  if (f["owner"] == actor)
    f["count"] = length(f["members"]);
    f["expired"] = f["expires_at"] <= time() ? true | false;
    active = {@active, mapdelete(f, "members")};
  endif
endfor
for report in (history ? this.fixture_history | {})
  if (report["owner"] == actor && report["completed_at"] + 86400 > time())
    done = {@done, report};
  endif
endfor
return ["fixtures" -> active, "history" -> done];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_open"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_open
":fixture_open(MAP request, INT minutes) => MAP";
"Reserve the name and a monotonic identifier before constructing members.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{request, minutes} = args;
label = `request["name"] ! E_RANGE => ""';
description = `request["description"] ! E_RANGE => ""';
if (typeof(label) != STR || length(label) > 48 || !match(label, "^[a-zA-Z][a-zA-Z0-9_-]*$") || match(label, "^fixture-[0-9]+$"))
  raise(E_INVARG, "Use a unique fixture name starting with a letter, up to 48 characters.");
elseif (typeof(description) != STR || length(description) > 240)
  raise(E_INVARG, "Use a description of up to 240 characters.");
endif
count = 0;
for f in (mapvalues(this.fixture_registry))
  if (f["name"] == label)
    raise(E_INVARG, "Fixture name already in use.");
  elseif (f["owner"] == player)
    count = count + 1;
  endif
endfor
if (count >= this.fixture_policy["max_active"])
  raise(E_QUOTA, "Clean up an existing fixture first.");
endif
key = tostr("fixture-", this.fixture_next);
this.fixture_next = this.fixture_next + 1;
this.fixture_registry[key] = ["fixture_id" -> key, "name" -> label, "description" -> description, "owner" -> player, "created_at" -> time(), "expires_at" -> time() + 60 * minutes, "members" -> [], "status" -> "active", "issues" -> {}];
if (specs = `request["objects"] ! E_RANGE => {}')
  return this:fixture_add(key, specs, false, true);
endif
return this.fixture_registry[key];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_action"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_action
":fixture_action(MAP f, STR op, MAP request, INT minutes) => MAP";
"Keep expired fixtures available for inspection, recovery and explicit extension.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{f, op, r, minutes} = args;
key = f["fixture_id"];
if (op == "inspect")
  return this:fixture_overview(f, `r["include_properties"] ! E_RANGE => {}');
elseif (op == "cleanup")
  return this:fixture_cleanup(key, `r["preview"] ! E_RANGE => false');
elseif (op == "extend")
  deadline = min(max(time(), f["expires_at"]) + minutes * 60, time() + this.fixture_policy["max_minutes"] * 60);
  this.fixture_registry[key]["expires_at"] = deadline;
  if (maphaskey(f, "expired_attempt"))
    this.fixture_registry[key] = mapdelete(this.fixture_registry[key], "expired_attempt");
  endif
  return ["fixture_id" -> key, "expires_at" -> deadline];
elseif (op == "untrack")
  id = `r["member"] ! E_RANGE => ""';
  if (!maphaskey(f["members"], id))
    raise(E_INVARG, "Unknown fixture member.");
  endif
  this:fixture_release(f["members"][id]);
  this.fixture_registry[key]["members"] = mapdelete(f["members"], id);
  this.fixture_registry[key]["issues"] = setremove(f["issues"], id);
  if (!this.fixture_registry[key]["issues"])
    this.fixture_registry[key]["status"] = "active";
  endif
  return ["fixture_id" -> key, "untracked" -> id, "object" -> f["members"][id]["object"]];
elseif (f["owner"] != player || f["expires_at"] <= time())
  raise(E_PERM, "Only the owner may add objects to an unexpired fixture.");
endif
return this:fixture_add(key, `r["objects"] ! E_RANGE => {}', op == "register" ? true | false, false);
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_release"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_release
":fixture_release(MAP row) => NONE";
"Remove the local identity tag only from the original owned object.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{row} = args;
o = row["object"];
if (valid(o) && o.owner == player && "mcp_fixture_token" in properties(o) && equal(o.mcp_fixture_token, row["instance_id"]))
  delete_property(o, "mcp_fixture_token");
endif
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_validate"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_validate
":fixture_validate(MAP f, LIST specs, BOOL adopt) => NONE";
"Validate names, parents, locations and option types before allocating anything.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{f, specs, adopt} = args;
ids = mapkeys(f["members"]);
if (typeof(specs) != LIST || !specs || length(ids) + length(specs) > this.fixture_policy["max_objects"])
  raise(E_INVARG, "Expected a nonempty object list within the fixture limit.");
endif
for spec in (specs)
  if (typeof(spec) != MAP || typeof(id = `spec["id"] ! E_RANGE => 0') != STR || !match(id, "^[a-zA-Z][a-zA-Z0-9_-]*$") || length(id) > 40 || id in ids)
    raise(E_INVARG, "Each object requires a unique local id starting with a letter.");
  endif
  ids = {@ids, id};
  keys = adopt ? {"object", "id"} | {"id", "parent", "name", "aliases", "location", "properties"};
  for key in (mapkeys(spec))
    if (!(key in keys))
      raise(E_INVARG, "Unknown object option " + key);
    endif
  endfor
  if (adopt)
    ref = `spec["object"] ! E_RANGE => ""';
    if (typeof(ref) != STR || !match(ref, "^#[0-9]+$"))
      raise(E_INVARG, "Register a numbered object.");
    endif
    this:resolve_object(ref);
    continue;
  endif
  base = this:resolve_object(`spec["parent"] ! E_RANGE => ""');
  if (is_player(base) || base == #0 || base == this || `property_info(base, "mcp_fixture_token") ! E_PROPNF => 0')
    raise(E_INVARG, "Expected a generic parent.");
  elseif (typeof(`spec["properties"] ! E_RANGE => []') != MAP || typeof(`spec["aliases"] ! E_RANGE => {}') != LIST)
    raise(E_INVARG, "Expected a properties map and a list of aliases.");
  endif
  for label in ({`spec["name"] ! E_RANGE => "default"', @`spec["aliases"] ! E_RANGE => {}'})
    if (typeof(label) != STR || !label || length(label) > 120)
      raise(E_INVARG, "Use names and aliases of 1 to 120 characters.");
    endif
  endfor
endfor
for spec in (specs)
  if (maphaskey(spec, "location") && (!(spec["location"] in ids) || spec["location"] == spec["id"]))
    raise(E_INVARG, "Location must be another member.");
  endif
endfor
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_add"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_add
":fixture_add(STR key, LIST specs, BOOL adopt, BOOL creating) => MAP";
"Record each allocation before configuration. Publish adoptions together without recycling on failure.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{key, specs, adopt, creating} = args;
f = this.fixture_registry[key];
creator = f["owner"];
rows = f["members"];
added = [];
try
  this:fixture_validate(f, specs, adopt);
  "Stock ToastCore also charges the creation against the unmeasured limit before adding the local tag.";
  if (!adopt && !creator.wizard && $quota_utils:get_size_quota(creator, 1)[4] + length(specs) >= $quota_utils.max_unmeasured)
    raise(E_QUOTA, "Insufficient unmeasured object quota for these members and their identity tags.");
  endif
  for spec in (specs)
    if (ticks_left() < 32000 || seconds_left() < 2)
      suspend(0);
    endif
    id = spec["id"];
    if (!this.fixture_enabled)
      raise(E_PERM);
    elseif (adopt)
      o = this:resolve_object(spec["object"]);
      if (o in mapvalues(added))
        raise(E_INVARG, "Repeated object.");
      endif
    else
      o = $recycler:_create(this:resolve_object(spec["parent"]), creator);
    endif
    if (typeof(o) != OBJ || !valid(o))
      raise(typeof(o) == ERR ? o | E_INVARG, "Creation failed. Check parent and quota.");
    endif
    if (!adopt)
      rows[id] = ["object" -> o, "instance_id" -> "", "owner" -> creator, "parents" -> parents(o), "adopted" -> false, "tracked_at" -> time()];
      this.fixture_registry[key]["members"] = rows;
      added[id] = o;
    endif
    rows[id] = this:fixture_record(o, creator, adopt);
    added[id] = o;
    if (!adopt)
      this.fixture_registry[key]["members"] = rows;
    endif
  endfor
  for spec in (specs)
    if (ticks_left() < 25000 || seconds_left() < 2)
      suspend(0);
    endif
    if (!adopt)
      this:fixture_configure(spec, rows, creator);
    endif
    this:fixture_member(rows[spec["id"]]);
  endfor
  this.fixture_registry[key]["members"] = rows;
  return ["fixture_id" -> key, "name" -> f["name"], "expires_at" -> f["expires_at"], "objects" -> added, "status" -> f["status"]];
except e (ANY)
  response = ["fixture_id" -> key, "error" -> toliteral(e[1]), "message" -> e[2]];
  if (adopt)
    for member in (mapkeys(added))
      `this:fixture_release(rows[member]) ! ANY';
    endfor
  elseif (added)
    response["rollback"] = this:fixture_cleanup(key, false, mapkeys(added), true);
  endif
  if (creating && !this.fixture_registry[key]["members"])
    this.fixture_registry = mapdelete(this.fixture_registry, key);
  endif
  return response;
endtry
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_record"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_record
":fixture_record(OBJ o, OBJ creator, BOOL adopted) => MAP";
"Use a private, local generation token so reusing an object number cannot authorize cleanup.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{o, creator, adopted} = args;
if (!valid(o) || o.owner != creator || is_player(o) || o.programmer || o.wizard || o == this || o == #0 || children(o))
  raise(E_INVARG, "Expected an owned non-player instance without descendants.");
elseif (`property_info(o, "mcp_fixture_token") ! E_PROPNF => 0')
  raise(E_INVARG, "Object already tagged.");
elseif (adopted && this:corerefs(tostr(o)))
  raise(E_INVARG, "System references cannot be adopted.");
endif
token = tostr(this, "-", task_id(), "-", time(), "-", random(1000000000));
add_property(o, "mcp_fixture_token", token, {creator, ""});
return ["object" -> o, "instance_id" -> token, "parents" -> parents(o), "owner" -> creator, "adopted" -> adopted, "tracked_at" -> time()];
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_member"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_member
":fixture_member(MAP row) => OBJ";
"Accept only the recorded incarnation, owner and ancestry of a non-player object.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{row} = args;
o = row["object"];
if (!valid(o))
  raise(E_INVARG, "already_recycled");
elseif (is_player(o) || o == #0 || o == this || o.wizard || o.programmer)
  raise(E_INVARG, "protected");
elseif (!row["instance_id"] || !("mcp_fixture_token" in properties(o)) || !equal(o.mcp_fixture_token, row["instance_id"]) || !valid(o))
  raise(E_INVARG, "identity_changed");
elseif (o.owner != row["owner"])
  raise(E_INVARG, "owner_changed");
elseif (!equal(parents(o), row["parents"]))
  raise(E_INVARG, "parent_changed");
endif
return o;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_configure"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_configure
":fixture_configure(MAP spec, MAP members, OBJ creator) => NONE";
"Configure only a newly allocated object, with the creator's ordinary access.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{spec, members, creator} = args;
row = members[spec["id"]];
values = [];
for value, key in (`spec["properties"] ! E_RANGE => []')
  if (key in {"name", "owner", "location", "contents", "r", "w", "f", "programmer", "wizard", "anonymous", "mcp_fixture_token", "size_quota", "queued_task_limit", "aliases", "create_date", "owned_objects", "ownership_quota", "object_size"})
    raise(E_INVARG, "Reserved property " + key);
  endif
  values[key] = this:fixture_value(value, members);
endfor
o = this:fixture_member(row);
if (maphaskey(spec, "location"))
  loc = this:fixture_member(members[spec["location"]]);
endif
for value, key in (values)
  property_info(o, key);
  o.(key) = value;
endfor
if (maphaskey(spec, "name"))
  o:set_name(spec["name"]);
  if (!valid(o) || o.mcp_fixture_token != row["instance_id"] || o.owner != creator || !equal(o.name, spec["name"]))
    raise(E_INVARG, "Name change failed or object changed.");
  endif
endif
if (maphaskey(spec, "aliases"))
  if (typeof(o:set_aliases(spec["aliases"])) == ERR || !valid(o) || o.mcp_fixture_token != row["instance_id"] || o.owner != creator)
    raise(E_INVARG, "Alias change failed or object changed.");
  endif
endif
if (maphaskey(spec, "location"))
  if (!valid(loc) || loc.mcp_fixture_token != members[spec["location"]]["instance_id"] || loc.owner != creator)
    raise(E_INVARG, "Destination changed.");
  endif
  move(o, loc);
  if (o.location != loc)
    raise(E_INVARG, "Move failed.");
  endif
endif
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_value"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_value
":fixture_value(VAR value, MAP members, ?INT depth=0) => VAR";
"Decode nested references and reject unsupported values before writing a property.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{value, members, ?depth = 0} = args;
if (depth > 12)
  raise(E_INVARG, "Too many nested values.");
elseif (typeof(value) == LIST)
  result = {};
  for item in (value)
    result = {@result, this:fixture_value(item, members, depth + 1)};
  endfor
  return result;
elseif (typeof(value) == MAP && length(value) == 1 && maphaskey(value, "ref"))
  id = value["ref"];
  if (typeof(id) != STR || !maphaskey(members, id))
    raise(E_INVARG, "Unknown fixture reference.");
  endif
  return this:fixture_member(members[id]);
elseif (typeof(value) == MAP && length(value) == 1 && maphaskey(value, "object"))
  return this:resolve_object(value["object"]);
elseif (typeof(value) == MAP)
  result = [];
  for item, key in (value)
    result[key] = this:fixture_value(item, members, depth + 1);
  endfor
  return result;
elseif (typeof(value) == BOOL)
  return value ? true | false;
elseif (!(typeof(value) in {STR, INT, FLOAT}))
  raise(E_INVARG, "Use a JSON value other than null.");
endif
return value;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_normalize"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_normalize
":fixture_normalize(VAR value, ?INT depth=0) => VAR";
"Rebuild stored booleans before JSON encoding, including values inside lists and maps.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{value, ?depth = 0} = args;
if (depth > 16)
  raise(E_QUOTA);
elseif (typeof(value) == BOOL)
  return value ? true | false;
elseif (typeof(value) == LIST)
  result = {};
  for item in (value)
    result = {@result, this:fixture_normalize(item, depth + 1)};
  endfor
  return result;
elseif (typeof(value) == MAP)
  result = [];
  for item, key in (value)
    result[key] = this:fixture_normalize(item, depth + 1);
  endfor
  return result;
endif
return value;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_overview"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_overview
":fixture_overview(MAP f, ?LIST props={}) => MAP";
"Report live member state and the same eligibility decisions as a cleanup preview.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{f, ?props = {}} = args;
if (typeof(props) != LIST || length(props) > 12)
  raise(E_INVARG, "Inspect up to 12 named properties.");
endif
for field in (props)
  if (typeof(field) != STR || !field || length(field) > 80)
    raise(E_INVARG, "Expected property names.");
  endif
endfor
preview = this:fixture_cleanup(f["fixture_id"], true);
rows = [];
for row, id in (f["members"])
  if (ticks_left() < 18000)
    suspend(0);
  endif
  detail = this:fixture_describe(row, props);
  detail["cleanup"] = preview["results"][id];
  rows[id] = detail;
endfor
f["members"] = rows;
f["expired"] = time() >= f["expires_at"] ? true | false;
return f;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_describe"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_describe
":fixture_describe(MAP row, LIST props) => MAP";
"Read selected properties as the caller and distinguish stale records from live objects.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{row, props} = args;
try
  o = this:fixture_member(row);
  row["name"] = o.name;
  row["adopted"] = row["adopted"] ? true | false;
  row["location"] = o.location;
  row["contents"] = o.contents[1..min(50, $)];
  row["children"] = length(children(o));
  row["status"] = "valid";
  if (props)
    row["properties"] = this:inspection_properties(o, props, true, false, true);
    if (!valid(o) || !equal(o.mcp_fixture_token, row["instance_id"]))
      raise(E_INVARG, "identity_changed");
    endif
  endif
except e (ANY)
  row["status"] = e[1] == E_INVARG ? e[2] | toliteral(e[1]);
endtry
return row;
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_check"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_check
":fixture_check(MAP row, LIST inside, LIST removed) => STR";
"Never displace unrelated contents, descendants or objects moved outside the fixture.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{row, inside, removed} = args;
try
  o = this:fixture_member(row);
  if (children(o))
    return "has_children";
  elseif (o.location != $nothing && !(o.location in inside))
    return "outside_fixture";
  elseif (`o.recycle_denied ! E_PROPNF => 0')
    return "recycle_denied";
  endif
  pending = 0;
  for item in (o.contents)
    if (!(item in inside))
      return "foreign_contents";
    elseif (!(item in removed))
      pending = 1;
    endif
  endfor
  if (pending)
    return "waiting_for_contents";
  elseif (this:corerefs(tostr(o)))
    return "system_reference";
  endif
except e (ANY)
  return e[1] == E_INVARG ? e[2] | toliteral(e[1]);
endtry
return "eligible";
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_dispose"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_dispose
":fixture_dispose(MAP row, LIST inside) => STR";
"Repeat live checks before the normal recycler and verify that this incarnation is gone.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{row, inside} = args;
try
  status = this:fixture_check(row, inside, {});
  if (status != "eligible")
    return status;
  endif
  o = this:fixture_member(row);
  if (o.contents || children(o) || (o.location != $nothing && !(o.location in inside)))
    return "object_changed";
  endif
  result = $recycler:_recycle(o);
  if (!valid(o))
    return "recycled";
  endif
  return typeof(result) == ERR ? toliteral(result) | "recycle_failed";
except e (ANY)
  return toliteral(e[1]);
endtry
.

;;add_verb({{FEATURE}}, {{{PROGRAMMER}}, "rxd", "fixture_cleanup"}, {"this", "none", "this"}); notify(player, "MOO-MCP-INSTALL true");
@program {{FEATURE}}:fixture_cleanup
":fixture_cleanup(STR key, BOOL preview, ?LIST only={}, ?BOOL rollback=false) => MAP";
"Recycle leaves first. A failed addition only unwinds new allocations.";
if (caller != this || caller_perms() != this.mcp_programmer || player != this.mcp_programmer || !player.programmer || !this.fixture_enabled)
  raise(E_PERM);
endif
{key, preview, ?only = {}, ?rollback = false} = args;
f = this.fixture_registry[key];
rows = f["members"];
pending = rollback ? only | mapkeys(rows);
result = [];
removed = {};
inside = {};
for row in (mapvalues(rows))
  if (ticks_left() < 15000)
    suspend(0);
  endif
  if (typeof(live = `this:fixture_member(row) ! ANY => 0') == OBJ)
    inside = {@inside, live};
  endif
endfor
while (pending)
  prior = pending;
  for id in (prior)
    if (ticks_left() < 26000 || seconds_left() < 2)
      suspend(0);
    endif
    row = rows[id];
    status = this:fixture_check(row, inside, removed);
    if (status == "eligible")
      status = preview ? "would_recycle" | this:fixture_dispose(row, inside);
    endif
    result[id] = status;
    if (status in {"recycled", "already_recycled", "would_recycle"})
      removed = {@removed, row["object"]};
      pending = setremove(pending, id);
      rows = mapdelete(rows, id);
      if (!preview)
        this.fixture_registry[key]["members"] = rows;
      endif
    endif
  endfor
  if (length(pending) == length(prior))
    break;
  endif
endwhile
report = ["fixture_id" -> key, "name" -> f["name"], "owner" -> f["owner"], "preview" -> preview, "results" -> result, "blocked" -> pending, "remaining" -> length(rows)];
if (!preview)
  if (!rows && !rollback)
    this.fixture_registry = mapdelete(this.fixture_registry, key);
    report["completed_at"] = time();
    this.fixture_history = {mapdelete(report, "results"), @this.fixture_history[1..min($, this.fixture_policy["history_count"] - 1)]};
  else
    "A partial rollback did not check existing members. Keep their blockers.";
    issues = rollback ? {@f["issues"], @pending} | pending;
    this.fixture_registry[key]["status"] = issues ? "blocked" | "active";
    this.fixture_registry[key]["issues"] = issues;
  endif
endif
return report;
.

;;{{FEATURE}}.feature_verbs = {"@mcp"}; added = {{PROGRAMMER}}:add_feature({{FEATURE}}); notify(player, "MOO-MCP-INSTALL " + generate_json(["attached" -> ({{FEATURE}} in {{PROGRAMMER}}.features) && added == 1, "object" -> tostr({{FEATURE}}), "programmer" -> tostr({{PROGRAMMER}})]));
