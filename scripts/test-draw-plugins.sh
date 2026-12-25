#!/bin/sh
# Test the same D3D11 plugin stages and DXGI presenter as any SDK consumer.
set -eu
exec sh "$(dirname "$0")/../sdk/modules/client/tests/draw-d3d11.sh"
