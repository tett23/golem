git clone https://github.com/tett23/emet
cd emet
prefix="$HOME/.local/opt/emet-peg-hs-6643a41"
scripts/setup-peg-hs.sh "$prefix"
export LIBPEGHS="$prefix/lib/shared/libpeghs.dylib"
cargo build --release --locked
