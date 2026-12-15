# Sends initialize and exit to `emet lsp` over standard input.
init='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"processId":null,"rootUri":null,"capabilities":{}}}'
bye='{"jsonrpc":"2.0","method":"exit"}'
printf 'Content-Length: %d\r\n\r\n%s' ${#init} "$init" > request.bin
printf 'Content-Length: %d\r\n\r\n%s' ${#bye} "$bye" >> request.bin
"$EMET" lsp < request.bin
rm -f request.bin
