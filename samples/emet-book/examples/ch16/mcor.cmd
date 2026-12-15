$EMET build fact.emet --emit mcore-ir -o fact.mcor; head -c 16 fact.mcor | xxd; rm fact.mcor
