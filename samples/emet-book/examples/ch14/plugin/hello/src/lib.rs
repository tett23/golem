//! Minimal Golem plugin: inline [greet: NAME] and block @greeting NAME.
use golem_plugin_sdk::*;

fn describe() -> Description {
    Description {
        commands: vec!["greet".into()],
        blocks: vec!["greeting".into()],
        ..Default::default()
    }
}

fn plain(xs: &[Inline]) -> String {
    xs.iter()
        .map(|x| match x {
            Inline::Text { text, .. } => text.as_str(),
            _ => "",
        })
        .collect()
}

fn invoke(req: Request) -> Response {
    match req {
        Request::Command(c) => {
            let name = c.slots.first().map(|s| plain(s)).unwrap_or_default();
            if name.is_empty() {
                return Response::inlines(vec![]).with(Diagnostic {
                    code: "empty".into(),
                    severity: Severity::Error,
                    span: c.span,
                    message: "名前を書いてください".into(),
                });
            }
            Response::inlines(vec![Inline::Text { span: c.span, text: format!("こんにちは、{name}さん"), origins: None }])
        }
        Request::Block(b) => {
            let name = match b.args.first() {
                Some(Arg::Positional(ArgValue::Str(s))) => s.clone(),
                _ => "名無し".into(),
            };
            Response::blocks(vec![Block {
                span: b.span,
                label: None,
                lang: None,
                body: BlockBody::Paragraph {
                    style: None,
                    inlines: vec![Inline::Text { span: b.span, text: format!("ようこそ、{name}さん。"), origins: None }],
                },
            }])
        }
        Request::Filter(f) => Response::document(f.document),
    }
}

export_plugin!(describe, invoke);
