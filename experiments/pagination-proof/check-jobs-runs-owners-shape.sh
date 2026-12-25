#!/bin/sh
# Root ADR 0352: flowSlotIds, which JobsRunsOwners copies as `bare` (a flow
# without slot ids has no owner in itemOwners), is in BookParts.hs as
# copied: the flows of a book part and of a box, the lines of a paragraph,
# a continued paragraph, a definition term, a stanza, a code block, a ruled
# block and a table, the first line of a heading, the id of a figure and of
# a wrapped figure with the lines beside it, and none of any other flow.
# A split figure (FSplitFigure, root ADR 0623) gives the ids of its parts;
# Whole.lean's Flow has none, so the theorems are of flows without one.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
parts=$root/modules/golem-layout/src/Golem/Layout/Paginate/BookParts.hs
expected='flowSlotIds :: FlowAt position -> [Int]
flowSlotIds = \case
  FBookPart _ _ _ _ body -> concatMap flowSlotIds body
  FParagraph _ ls -> map lbId ls
  FContinued _ ls -> map lbId ls
  FDefTerm ls -> map lbId ls
  FStanza _ vs -> map lbId (concat vs)
  FHeading _ _ _ ls -> map lbId (take 1 ls)
  FFigure i _ _ _ -> [i]
  FSplitFigure parts -> concatMap flowSlotIds parts
  FPageFigure i _ _ -> [i]
  FWrapped i _ _ _ beside -> i : map lbId beside
  FTable _ _ header rows caption _ -> map lbId (header <> concat rows <> caption)
  FCode _ _ _ _ _ rows -> map lbId rows
  FRuled {frBody = body} -> case body of RuledLines _ ls -> map lbId ls; RuledHeading _ _ ls -> map lbId (take 1 ls)
  FBoxed _ _ _ body -> concatMap flowSlotIds body
  _ -> []'
actual=$(sed -n '/^flowSlotIds :: FlowAt position -> \[Int\]$/,/^$/p' "$parts" | sed '/^$/d')
if [ "$actual" != "$expected" ]; then
  echo "flowSlotIds in $parts is not the one JobsRunsOwners copies" >&2
  exit 1
fi
