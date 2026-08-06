#!/bin/bash

OUTPUT_FILE="kube_stack_context.txt"

> "$OUTPUT_FILE"

find . -name ".git" -prune -o -type f \
    -not -name "LICENSE" \
    -not -name "$OUTPUT_FILE" \
    -not -name "$(basename "$0")" \
    -print | sort | while read -r filepath; do
    
    filename="${filepath#./}"
    
    echo "${filename}:" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"
    
    cat "$filepath" >> "$OUTPUT_FILE"
    
    echo "" >> "$OUTPUT_FILE"
    echo "" >> "$OUTPUT_FILE"
done

echo "Tiedostot koottu tiedostoon: $OUTPUT_FILE"
