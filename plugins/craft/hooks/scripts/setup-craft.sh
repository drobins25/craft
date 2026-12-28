#!/bin/bash
# Setup-craft: Initialize the .craft directory structure
# Called by /craft:init command
#
# Usage: setup-craft.sh [project-type]
#   project-type: "ui" (default) or "cli"

set -e

# Get project type from argument (default: ui)
PROJECT_TYPE="${1:-ui}"

# Templates sit in the plugin's templates folder, named from this script's own
# folder (hooks/scripts), because the Bash tool does not export the plugin root variable.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR%/hooks/scripts}/templates"

# Set design templates directory based on project type
if [ "$PROJECT_TYPE" = "cli" ]; then
  DESIGN_TEMPLATES="$TEMPLATES_DIR/craft/design-cli"
else
  DESIGN_TEMPLATES="$TEMPLATES_DIR/craft/design"
fi

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

echo ""
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BLUE}  CRAFT SETUP${NC}"
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# Create directory structure
echo "Creating directory structure..."
echo "  Project type: $PROJECT_TYPE"

mkdir -p .craft/backlog
mkdir -p .craft/cycles
mkdir -p .craft/projects
mkdir -p .craft/design
mkdir -p .craft/requests

# Inspiration directory only for UI projects
if [ "$PROJECT_TYPE" != "cli" ]; then
  mkdir -p .craft/inspiration
fi

echo -e "  ${GREEN}✓${NC} Created .craft directories"

# Initialize git repository if not already one
if [ ! -d .git ]; then
  git init
  echo -e "  ${GREEN}✓${NC} Initialized git repository"
else
  echo -e "  ${GREEN}✓${NC} Git repository already exists"
fi

# Copy template files
echo "Setting up configuration files..."

# Get current date
DATE=$(date +%Y-%m-%d)

# A file already there holds what the user saved, so setup writes only missing ones
kept() {
  [ -e "$1" ] || return 1
  echo -e "  ${GREEN}✓${NC} ${1#.craft/} already exists - kept"
}

# Quality configuration
if ! kept .craft/quality.yaml && [ -f "$TEMPLATES_DIR/craft/quality.yaml" ]; then
  cp "$TEMPLATES_DIR/craft/quality.yaml" .craft/quality.yaml
  echo -e "  ${GREEN}✓${NC} Created quality.yaml"
fi

# Component patterns (UI only)
if ! kept .craft/design/components.md && [ -f "$DESIGN_TEMPLATES/components.md" ]; then
  sed "s/{{DATE}}/$DATE/g" "$DESIGN_TEMPLATES/components.md" > .craft/design/components.md
  echo -e "  ${GREEN}✓${NC} Created design/components.md"
fi

# Locked patterns
if ! kept .craft/design/locked.md && [ -f "$DESIGN_TEMPLATES/locked.md" ]; then
  sed "s/{{DATE}}/$DATE/g" "$DESIGN_TEMPLATES/locked.md" > .craft/design/locked.md
  echo -e "  ${GREEN}✓${NC} Created design/locked.md"
fi

# Animation patterns (UI only)
if ! kept .craft/design/animations.md && [ -f "$DESIGN_TEMPLATES/animations.md" ]; then
  sed "s/{{DATE}}/$DATE/g" "$DESIGN_TEMPLATES/animations.md" > .craft/design/animations.md
  echo -e "  ${GREEN}✓${NC} Created design/animations.md"
fi

# Schemas (CLI only)
if ! kept .craft/design/schemas.md && [ -f "$DESIGN_TEMPLATES/schemas.md" ]; then
  sed "s/{{DATE}}/$DATE/g" "$DESIGN_TEMPLATES/schemas.md" > .craft/design/schemas.md
  echo -e "  ${GREEN}✓${NC} Created design/schemas.md"
fi

# Inspiration files (UI projects only)
# SKIP_INSPIRATION=1 means Phase 3 inspiration session captured custom sources - don't overwrite
if [ "$PROJECT_TYPE" != "cli" ]; then
  if [ "${SKIP_INSPIRATION:-0}" != "1" ]; then
    if ! kept .craft/inspiration/sites.md && [ -f "$TEMPLATES_DIR/craft/inspiration/sites.md" ]; then
      sed "s/{{DATE}}/$DATE/g" "$TEMPLATES_DIR/craft/inspiration/sites.md" > .craft/inspiration/sites.md
      echo -e "  ${GREEN}✓${NC} Created inspiration/sites.md"
    fi

    if ! kept .craft/inspiration/patterns.md && [ -f "$TEMPLATES_DIR/craft/inspiration/patterns.md" ]; then
      sed "s/{{DATE}}/$DATE/g" "$TEMPLATES_DIR/craft/inspiration/patterns.md" > .craft/inspiration/patterns.md
      echo -e "  ${GREEN}✓${NC} Created inspiration/patterns.md"
    fi
  else
    echo -e "  ${GREEN}✓${NC} Skipped inspiration files (sites.md already exists - preserving custom content)"
  fi
fi

# Global state
if ! kept .craft/.global-state && [ -f "$TEMPLATES_DIR/craft/.global-state" ]; then
  cp "$TEMPLATES_DIR/craft/.global-state" .craft/.global-state
  echo -e "  ${GREEN}✓${NC} Created .global-state"
fi

echo ""
echo -e "${GREEN}Craft initialized!${NC} (project type: $PROJECT_TYPE)"
echo ""
echo "Next steps:"
if [ "$PROJECT_TYPE" = "cli" ]; then
  echo "  1. Edit .craft/project.md with your tech stack"
  echo "  2. Add your patterns to .craft/design/locked.md"
  echo "  3. Create your first story with /craft:story-new"
else
  echo "  1. Run /craft:init to configure project DNA"
  echo "  2. Add inspiration sites to .craft/inspiration/sites.md"
  echo "  3. Create your first story with /craft:story-new"
fi
echo ""
echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
