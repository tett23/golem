panini lint ja.txt --lang ja --emit-ir | jq -c 'select(.kind == "token") | [.surface, .lemma, .range]'
