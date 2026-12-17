#!/usr/bin/env bash
set -euo pipefail

# Computes the next Semantic Version and Markdown changelog from Conventional Commits
# since the latest `vX.Y.Z` tag.
#
# Usage:
#   ./scripts/next-version.sh [--bump auto|patch|minor|major] [--version X.Y.Z]
#   ./scripts/next-version.sh --notes [--prev-tag v1.0.0]

MODE="vars"
BUMP="auto"
EXPLICIT_VERSION=""
PREV_TAG_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --notes) MODE="notes"; shift ;;
    --bump) BUMP="$2"; shift 2 ;;
    --version) EXPLICIT_VERSION="${2#v}"; shift 2 ;;
    --prev-tag) PREV_TAG_OVERRIDE="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

PREV_TAG="${PREV_TAG_OVERRIDE:-$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' 2>/dev/null || true)}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

if [[ -n "$PREV_TAG" ]]; then
  LOG_RANGE="${PREV_TAG}..HEAD"
else
  LOG_RANGE="HEAD"
fi

if [[ "$MODE" == "notes" ]]; then
  COMMITS="$(git log --no-merges --pretty=format:'%s (%h)' "$LOG_RANGE" 2>/dev/null || true)"
  if [[ -z "$COMMITS" ]]; then
    echo "- Maintenance release and dependency/packaging updates."
    exit 0
  fi

  FEATURES="$(printf '%s\n' "$COMMITS" | grep -E '^feat(\([^)]+\))?!?: ' || true)"
  FIXES="$(printf '%s\n' "$COMMITS" | grep -E '^(fix|perf)(\([^)]+\))?!?: ' || true)"
  OTHER="$(printf '%s\n' "$COMMITS" | grep -Ev '^(feat|fix|perf)(\([^)]+\))?!?: ' || true)"

  if [[ -n "$FEATURES" ]]; then
    echo "### Features"
    printf '%s\n' "$FEATURES" | sed 's/^/- /'
    echo ""
  fi
  if [[ -n "$FIXES" ]]; then
    echo "### Fixes & Performance"
    printf '%s\n' "$FIXES" | sed 's/^/- /'
    echo ""
  fi
  if [[ -n "$OTHER" ]]; then
    echo "### Maintenance & Improvements"
    printf '%s\n' "$OTHER" | sed 's/^/- /'
    echo ""
  fi
  exit 0
fi

# Compute next version
if [[ -n "$EXPLICIT_VERSION" ]]; then
  NEXT_VERSION="$EXPLICIT_VERSION"
  BUMP_KIND="explicit"
  SHOULD_RELEASE="true"
  REASON="explicit version requested"
else
  if [[ -z "$PREV_TAG" ]]; then
    NEXT_VERSION="1.0.0"
    BUMP_KIND="initial"
    SHOULD_RELEASE="true"
    REASON="no previous release tag found"
  else
    BASE="${PREV_TAG#v}"
    IFS='.' read -r MAJOR MINOR PATCH <<< "${BASE%%-*}"
    MAJOR="${MAJOR:-0}"
    MINOR="${MINOR:-0}"
    PATCH="${PATCH:-0}"

    SUBJECTS="$(git log --no-merges --pretty=format:'%s' "$LOG_RANGE" 2>/dev/null || true)"
    BODIES="$(git log --no-merges --pretty=format:'%B' "$LOG_RANGE" 2>/dev/null || true)"

    if [[ -z "$SUBJECTS" && "$BUMP" == "auto" ]]; then
      NEXT_VERSION="$BASE"
      BUMP_KIND="none"
      SHOULD_RELEASE="false"
      REASON="no new commits since ${PREV_TAG}"
    elif printf '%s\n' "$SUBJECTS" | grep -q '\[skip release\]' && [[ "$BUMP" == "auto" ]]; then
      NEXT_VERSION="$BASE"
      BUMP_KIND="none"
      SHOULD_RELEASE="false"
      REASON="latest commits marked [skip release]"
    else
      RESOLVED_BUMP="$BUMP"
      if [[ "$BUMP" == "auto" ]]; then
        if printf '%s\n' "$SUBJECTS" | grep -Eq '^[a-z]+(\([^)]+\))?!: ' || printf '%s\n' "$BODIES" | grep -q 'BREAKING CHANGE:'; then
          RESOLVED_BUMP="major"
        elif printf '%s\n' "$SUBJECTS" | grep -Eq '^feat(\([^)]+\))?: '; then
          RESOLVED_BUMP="minor"
        elif printf '%s\n' "$SUBJECTS" | grep -Eq '^(fix|perf|refactor|build|ci)(\([^)]+\))?: '; then
          RESOLVED_BUMP="patch"
        else
          RESOLVED_BUMP="none"
        fi
      fi

      case "$RESOLVED_BUMP" in
        major)
          NEXT_VERSION="$((MAJOR + 1)).0.0"
          BUMP_KIND="major"
          SHOULD_RELEASE="true"
          REASON="breaking changes detected"
          ;;
        minor)
          NEXT_VERSION="${MAJOR}.$((MINOR + 1)).0"
          BUMP_KIND="minor"
          SHOULD_RELEASE="true"
          REASON="feature commits detected"
          ;;
        patch)
          NEXT_VERSION="${MAJOR}.${MINOR}.$((PATCH + 1))"
          BUMP_KIND="patch"
          SHOULD_RELEASE="true"
          REASON="fix or improvement commits detected"
          ;;
        *)
          NEXT_VERSION="$BASE"
          BUMP_KIND="none"
          SHOULD_RELEASE="false"
          REASON="only non-release commits (e.g. docs/chore) since ${PREV_TAG}"
          ;;
      esac
    fi
  fi
fi

NEXT_TAG="v${NEXT_VERSION}"

printf 'SHOULD_RELEASE=%q\n' "$SHOULD_RELEASE"
printf 'NEXT_VERSION=%q\n' "$NEXT_VERSION"
printf 'NEXT_TAG=%q\n' "$NEXT_TAG"
printf 'PREV_TAG=%q\n' "$PREV_TAG"
printf 'BUMP_KIND=%q\n' "$BUMP_KIND"
printf 'BUILD_NUMBER=%q\n' "$BUILD_NUMBER"
printf 'REASON=%q\n' "$REASON"
