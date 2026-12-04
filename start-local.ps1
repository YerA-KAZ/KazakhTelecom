$ErrorActionPreference = 'Stop'
node (Join-Path $PSScriptRoot 'server\server.mjs')
