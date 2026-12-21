#!/bin/sh
# Prints the HAProxy version (FROM line of the Dockerfile) and the release tag (release.env) as key=value lines, for
# $GITHUB_OUTPUT and the checks. The single place where the tag scheme is defined.
set -eu
cd "$(dirname "$0")"
version=$(sed -n 's|^FROM docker.io/library/haproxy:\([0-9][0-9.]*\)-alpine[^ ]* AS haproxy$|\1|p' Dockerfile)
case $version in
    [0-9]*.[0-9]*.[0-9]*) ;;
    *) echo "no HAProxy version in the FROM line of the Dockerfile" >&2; exit 1 ;;
esac
# shellcheck source=release.env
. ./release.env
case $REVISION in
    1) tag="$version-sec" ;;
    [2-9] | [1-9][0-9]*) tag="$version-sec-r$REVISION" ;;
    *) echo "bad REVISION '$REVISION' in release.env" >&2; exit 1 ;;
esac
echo "version=$version"
echo "tag=$tag"
