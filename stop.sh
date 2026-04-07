#!/bin/bash
# Stop and clean up the ClickPi environment
set -e

echo "Stopping containers..."
docker compose down

read -p "Remove volumes (data will be lost)? [y/N] " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    docker compose down -v
    echo "✓ Containers stopped and volumes removed."
else
    echo "✓ Containers stopped. Volumes preserved."
fi
