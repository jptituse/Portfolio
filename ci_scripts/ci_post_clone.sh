#!/bin/sh
# Xcode Cloud runs this once it has cloned the repository. It writes the owner's TMDb key, the
# workflow's secret environment variable TMDB_API_KEY, into the app's Secrets.plist, which git leaves
# out, for the logos Seerr's answers leave out. Without it, the build ships no key and shows titles in
# their place. The key is never printed.
set -eu

secrets="$(cd "$(dirname "$0")/.." && pwd)/PortfolioTV/PortfolioTV/Secrets.plist"

if [ -z "${TMDB_API_KEY:-}" ]; then
    echo "TMDB_API_KEY isn't set: this build has no TMDb key, so logos of movies beyond the server are off."
    exit 0
fi

if ! printf '%s' "$TMDB_API_KEY" | grep -Eq '^[0-9A-Fa-f]{32}$'; then
    echo "warning: TMDB_API_KEY isn't a TMDb v3 API key (32 hexadecimal digits): the app won't use it, so logos are off."
fi

rm -f "$secrets"
plutil -create xml1 "$secrets"
plutil -insert TMDbAPIKey -string "$TMDB_API_KEY" "$secrets"
echo "Wrote the TMDb key to Secrets.plist."
