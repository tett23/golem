use std::io::{self, Read};
fn main() { let mut s = String::new(); io::stdin().read_to_string(&mut s).unwrap();
  let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos();
  let fs = std::fs::read_dir("/").is_ok();
  println!(r#"{{"kind":"diag","code":"clock","severity":"info","start":0,"end":0,"message":"now={t} fs_root_readable={fs}"}}"#); }
