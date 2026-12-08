# Convert a KEY=VALUE env file to a JSON object for `bao kv put ... -`.
# Skips comments and blank lines; strips one pair of surrounding quotes.
# Usage: jq -Rn -f mcp/env-to-json.jq file.env
[inputs
 | select(test("^[A-Za-z_][A-Za-z0-9_]*="))
 | capture("^(?<k>[^=]+)=(?<v>.*)$")
 | .v |= (sub("^\"(?<x>.*)\"$"; "\(.x)") | sub("^'(?<x>.*)'$"; "\(.x)"))
] | map({(.k): .v}) | add
