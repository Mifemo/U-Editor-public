#!/bin/bash
# Git Configuration Helper
# Sets up git user config, signing preferences, and merge strategies for U-Editor

set -e

# Color output
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}U-Editor Git Configuration Helper${NC}"
echo -e "${BLUE}========================================${NC}"

# Check if git is initialized
if [ ! -d .git ]; then
    echo -e "${YELLOW}No git repository found.${NC}"
    echo -e "${BLUE}Initializing git repository...${NC}"
    git init
    echo -e "${GREEN}✓ Git repository initialized${NC}"
fi

echo ""
echo -e "${BLUE}Configuring git user...${NC}"
git config user.name "U-Editor Team"
git config user.email "team@u-editor.dev"
echo -e "${GREEN}✓ User: $(git config user.name) <$(git config user.email)>${NC}"

echo ""
echo -e "${BLUE}Configuring merge strategy...${NC}"
git config merge.ff false
echo -e "${GREEN}✓ Merge strategy: no fast-forward (creates merge commits)${NC}"

echo ""
echo -e "${BLUE}Configuring default branch...${NC}"
git config --local init.defaultBranch main
echo -e "${GREEN}✓ Default branch: main${NC}"

echo ""
echo -e "${BLUE}Configuring line endings...${NC}"
git config core.safecrlf warn
echo -e "${GREEN}✓ Line ending safety: warn mode${NC}"

echo ""
echo -e "${BLUE}Configuring editor...${NC}"
git config core.editor "nano"
echo -e "${GREEN}✓ Default editor: nano${NC}"

echo ""
echo -e "${BLUE}========================================${NC}"
echo -e "${GREEN}Git configuration complete!${NC}"
echo -e "${BLUE}========================================${NC}"

echo ""
echo -e "${YELLOW}Current configuration:${NC}"
git config --local --list | grep -E "user\.|merge\.|init\.|core\." || true

echo ""
echo -e "${YELLOW}Tip: To configure commit signing (optional), run:${NC}"
echo "    git config user.signingKey <YOUR_KEY_ID>"
echo "    git config commit.gpgsign true"

