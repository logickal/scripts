#!/bin/bash

# Check if URL argument is provided
if [ -z "$1" ]; then
    echo "Usage: $0 <URL>"
    echo "Example: $0 https://www.youtube.com/watch?v=example"
    exit 1
fi

URL="$1"

# Extract audio and convert to WAV format
yt-dlp -x --audio-format wav "$URL"

# Check if command was successful
if [ $? -eq 0 ]; then
    echo "Audio extraction completed successfully!"
else
    echo "Error: Failed to extract audio"
    exit 1
fi
