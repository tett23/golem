// panini-lint WASI plugin: flag kanji spellings listed in --plugin-data
// (TSV: "kanji<TAB>kana") and suggest the kana spelling.
use std::io::{self, Read};

fn field<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let needle = format!("\"{key}\":\"");
    let start = line.find(&needle)? + needle.len();
    let end = start + line[start..].find('"')?;
    Some(&line[start..end])
}

fn range(line: &str) -> Option<(u32, u32)> {
    let start = line.find("\"range\":[")? + "\"range\":[".len();
    let end = start + line[start..].find(']')?;
    let (a, b) = line[start..end].split_once(',')?;
    Some((a.parse().ok()?, b.parse().ok()?))
}

fn main() -> io::Result<()> {
    let mut input = String::new();
    io::stdin().read_to_string(&mut input)?;
    let mut pairs: Vec<(String, String)> = Vec::new();
    for line in input.lines() {
        if line.starts_with("{\"kind\":\"plugin_data\"") {
            // TSV tabs arrive JSON-escaped as \t
            match field(line, "line").and_then(|l| l.split_once("\\t")) {
                Some((k, v)) => pairs.push((k.to_string(), v.to_string())),
                None => println!(r#"{{"kind":"data_error","message":"TSV の行に TAB がありません"}}"#),
            }
        } else if line.starts_with("{\"kind\":\"token\"") {
            let (Some(surface), Some((s, e))) = (field(line, "surface"), range(line)) else { continue };
            if let Some((_, kana)) = pairs.iter().find(|(k, _)| k == surface) {
                println!(
                    r#"{{"kind":"diag","code":"prefer-kana","severity":"info","start":{s},"end":{e},"message":"「{surface}」は「{kana}」と書きます","replacement":"{kana}"}}"#
                );
            }
        }
    }
    println!(r#"{{"kind":"describe","code":"prefer-kana","summary":"補助動詞などを仮名で書く"}}"#);
    Ok(())
}
