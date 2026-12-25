{- | How the source is read (docs/adr ADR 0013): the settings of the
[source] table of manifest.toml, shared by the manifest and the settings
a file gives itself.
-}
module Golem.Parser.SourceSettings
  ( ParagraphSeparator (..),
    SourceSettings (..),
    defaultSourceSettings,
    sourceKeys,
    manifestKeys,
    paragraphSeparators,
  )
where

import Control.DeepSeq (NFData)
import Data.Text (Text)
import GHC.Generics (Generic)

-- | How paragraphs are separated: by a blank line, or by a newline.
data ParagraphSeparator = BlankLineSeparated | LineSeparated
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

newtype SourceSettings = SourceSettings
  { ssParagraphSeparator :: ParagraphSeparator
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The line style, one paragraph a line (docs/adr/0193).
defaultSourceSettings :: SourceSettings
defaultSourceSettings = SourceSettings LineSeparated

paragraphSeparators :: [(Text, ParagraphSeparator)]
paragraphSeparators = [("blank-line", BlankLineSeparated), ("line", LineSeparated)]

{- | The keys of [source] and how a string value of each changes the
settings. An invalid value gives a message listing the accepted values.
-}
sourceKeys :: [(Text, Text -> Either Text (SourceSettings -> SourceSettings))]
sourceKeys = [("paragraph-separator", paragraphSeparator)]
  where
    paragraphSeparator v = case lookup v paragraphSeparators of
      Just separator -> Right (\s -> s {ssParagraphSeparator = separator})
      Nothing -> Left ("paragraph-separator は \"blank-line\" か \"line\" です: " <> v)

{- | The keys of manifest.toml, each by its last name: the keys of the top
table and the keys inside its tables, in the order the manifest reads them.
The names a writer chooses (of [vars], of [plugins] and of the data of a
plugin) are not among them. A key of @manifest that is one of these but
no key of 'sourceKeys' is G02164; one that is none of these G02050 (root
ADR 0547).
-}
manifestKeys :: [Text]
manifestKeys =
  [ "metadata",
    "id",
    "title",
    "title-reading",
    "language",
    "date",
    "edition",
    "publisher",
    "creators",
    "publisher-person",
    "contributors",
    "name",
    "reading",
    "role",
    "printings",
    "printing",
    "chapters",
    "file",
    "master",
    "page-numbering",
    "style",
    "start",
    "body-frame",
    "targets",
    "pdf",
    "isbn",
    "pdfa",
    "pdfua",
    "color-glyphs",
    "pdf-screen",
    "epub",
    "page-map",
    "fonts",
    "html",
    "text",
    "variants",
    "markdown",
    "font-licenses",
    "check",
    "plugins",
    "url",
    "path",
    "overrides",
    "block-overrides",
    "data",
    "filters",
    "plugin",
    "function",
    "filter",
    "files",
    "book-filters",
    "bibliography",
    "source",
    "diagnostics",
    "silence-notices",
    "silence-info",
    "functions",
    "requires",
    "vars"
  ]
    <> map fst sourceKeys
