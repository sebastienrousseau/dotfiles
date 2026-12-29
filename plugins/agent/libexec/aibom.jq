# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# The bill of materials (aibom.sh), from the MCP servers on standard input. A
# digest in base64 (npm's) becomes the hexadecimal CycloneDX wants; components
# that are the same are one, with every agent that uses it as a dependency.
. as $servers |
def lines: split("\n") | map(select(. != "") | split("\t"));
def hex: "0123456789abcdef" as $h | [range(0; length; 2) as $i | (.[$i] * 64 + .[$i + 1])
  | (. / 256 | floor), (. / 16 | floor) % 16, . % 16 | $h[.:. + 1]] | add;
def unbase64: ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/" | explode) as $a
  | sub("=+$"; "") | length as $n | [explode[] as $c | $a | index($c)] + [0, 0, 0]
  | .[:($n + 3) / 4 | floor * 4] | hex | .[:($n * 6 / 8 | floor) * 2];
def hashes: capture("^(?<alg>sha256|sha384|sha512)[:-](?<v>.+)$")
  | [{alg: (.alg | sub("sha"; "SHA-")), content: (if .v | test("^([0-9a-f]{64}|[0-9a-f]{96}|[0-9a-f]{128})$") then .v else .v | unbase64 end)}];
def properties: with_entries(select(.value)) | to_entries | map({name: "dot:\(.key)", value: (.value | tostring)});
def safe: strings | select(test("^[A-Za-z0-9][^\\s~\\\\]*$") and (contains("//") or contains($home) | not));
# A package as the lock, the registry or mise writes it: name, version, purl.
def package($ecosystem):
  (capture("^(?<name>((npm|pipx):)?.[^@=\\[]*)(\\[[^\\]]*\\])?((@|==)(?<version>.+))?$") // {name: .}) as $p
  | ($p.name | if startswith("npm:") then ["npm", .[4:]] elif startswith("pipx:") then ["pypi", .[5:]]
       elif test("^(aqua|github):[^/]+/[^/]+$") then ["github", sub("^[a-z]+:"; "")]
       elif startswith("github.com/") then ["github", .[11:]] else [$ecosystem, .] end) as [$type, $name]
  | {name: $name, version: $p.version, type: $type};
def purl: if .type and .version then "pkg:\(.type)/\(.name | gsub("@"; "%40"))@\(.version)" else null end;
def drop_nulls: with_entries(select(.value != null and .value != []));

($inventory.agents | map(.version as $version | {"bom-ref": "agent:\(.name)", type: "application", name, version,
   purl: (if $packages[.name] then $packages[.name] | package(null) | .version = $version | purl else null end),
   properties: ({kind: "agent", pin, hooks} | properties)} | drop_nulls)) as $agents
| [($models | lines[] | {agent: .[0], model: (.[1] | safe)}),
   ($ollama | lines[] | {agent: "ollama", model: .[0], version: .[1], sha: .[2]})] as $named
| [$servers[] | ($known[.command] // null) as $k
   | (if $k then ($k.package | package($k.ecosystem)) + {hashes: ($k.integrity // "" | hashes? // [])}
      else {name: .package, version, type: ({npx: "npm", bunx: "npm", pnpm: "npm", uvx: "pypi", pipx: "pypi"}[.command])} end) as $p
   | {agent, component: ({"bom-ref": "mcp:\(.name):\($p.name // .host // .command)@\($p.version // "unpinned")", type: "application",
      name, version: $p.version, purl: (if $p.name then $p | purl else null end), hashes: $p.hashes,
      properties: ({kind: "mcp-server", package: $p.name, host, pinned: (if $p.version then "yes" else "no" end)} | properties)} | drop_nulls)}] as $mcp
| [$skills | lines[] | {agents: (.[3] | split(" ")), component: {"bom-ref": "skill:\(.[0]):\(.[2][:12])", type: "data", name: .[0],
      version: (if .[1] == "-" then null else .[1] end), hashes: [{alg: "SHA-256", content: .[2]}],
      properties: ({kind: "skill"} | properties)} | drop_nulls}] as $skill
| [$named[] | {agent, component: ({"bom-ref": "model:\(.model)\(if .version then ":\(.version)" else "" end)", type: "machine-learning-model",
      name: .model, version, hashes: (if .sha // "" | test("^[0-9a-f]{64}$") then [{alg: "SHA-256", content: .sha}] else null end),
      properties: ({kind: "model"} | properties)} | drop_nulls)}] as $model
| ([$mcp[], $model[], ($skill[] | .component as $c | .agents[] | {agent: ., component: $c})]) as $uses
| ($agents | map(.["bom-ref"])) as $refs
| ([$uses[].component] | unique_by(.["bom-ref"])) as $parts
| ($refs | map(. as $ref | {ref: $ref, dependsOn: ([$uses[] | select("agent:" + .agent == $ref).component["bom-ref"]] | unique)})) as $links
| {bomFormat: "CycloneDX", specVersion: "1.6", version: 1,
   metadata: {timestamp: $time, tools: {components: [{type: "application", name: "dot", version: $dot}]},
     component: {"bom-ref": "workstation", type: "device", name: "workstation",
       properties: ({kind: "workstation", policy_sha256: $inventory.policy.sha256} | properties)}},
   components: ($agents + $parts),
   dependencies: ([{ref: "workstation", dependsOn: ($refs + ([$parts[]["bom-ref"]] - [$links[].dependsOn[]]))}]
     + $links + ($parts | map({ref: .["bom-ref"]})))}
