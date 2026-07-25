#!/bin/bash
# Double-click launcher for PhraseCounterApp.
#
# Why this exists: building and running needs a couple of Terminal commands
# run from inside the PhraseCounterApp/ package directory — not something a
# non-technical user should have to type by hand every time. Double-clicking
# this file (or right-click → Open, the first time — see below) does that
# for you.
#
# Why this builds a .app instead of just `swift run`: `swift run` produces a
# bare binary with a NEW ad-hoc code signature every single time it's
# recompiled. macOS ties the permissions you grant (Accessibility, access to
# djay's own library data) to that signature — so every recompile looks like
# a "new app" to macOS and asks you to re-grant permission all over again.
# Building a proper .app bundle with a fixed identifier (via
# scripts/build-app.sh) keeps the same identity across rebuilds, so
# permissions you've already granted keep working.
#
# First-run note (macOS Gatekeeper): if double-clicking does nothing or
# shows a security warning, right-click this file → Open → Open, once.
# After that first approval, double-click works normally.
set -e
cd "$(dirname "$0")/PhraseCounterApp"

echo "djay-phrase-tool — PhraseCounterApp"
echo "===================================="
echo
echo "Make sure djay Pro is already open with a track loaded before continuing."
echo "(First launch compiles the app and can take a minute or two.)"
echo

./scripts/build-app.sh
open build/PhraseCounterApp.app
