#!/bin/bash
# Reset settings and databases for THEYE projects

# Color codes for pretty output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Determine root paths
THEYE_ROOT="$HOME/Theye"
LOCAL_SHARE="$HOME/.local/share"

echo -e "${BLUE}=== THEYE Project Settings Resetter ===${NC}"

reset_app() {
  local app_name="$1"
  local appId="$2"
  
  echo -e "\nResetting settings for ${GREEN}$app_name${NC} (app id: $appId)..."
  
  # Remove profile files from shared folder
  if [ "$app_name" = "car_sales_system" ]; then
    rm -f "$THEYE_ROOT/company/company_profile.json" 2>/dev/null
    rm -f "$THEYE_ROOT/data/car_sales_system.db" 2>/dev/null
  elif [ "$app_name" = "produce_system" ]; then
    rm -f "$THEYE_ROOT/company/produce_profile.json" 2>/dev/null
    rm -f "$THEYE_ROOT/company/pos_profile.json" 2>/dev/null
    rm -f "$THEYE_ROOT/data/produce_system.db" 2>/dev/null
  else
    # POS apps (agri_pos, pharma_pos, supermarket_pos)
    rm -f "$THEYE_ROOT/company/pos_profile.json" 2>/dev/null
    rm -f "$THEYE_ROOT/data/${app_name}.db" 2>/dev/null
  fi
  
  # Remove local application support files (databases, preferences) to prevent adoption
  rm -rf "$LOCAL_SHARE/uk.sevenvoid.$appId" 2>/dev/null
  rm -rf "$LOCAL_SHARE/uk.sevenvoid.${appId}_control" 2>/dev/null
  rm -rf "$LOCAL_SHARE/uk.sevenvoid.car_sales_control" 2>/dev/null # Special case
  
  echo -e "✅ Reset complete for $app_name."
}

# Check if arguments are provided
if [ "$1" == "" ]; then
  echo -e "Usage: scripts/reset_settings.sh [app_name | all]"
  echo -e "Available apps: agri_pos, pharma_pos, supermarket_pos, produce_system, car_sales_system"
  echo -e "Or run: ${RED}scripts/reset_settings.sh all${NC} to reset everything."
  exit 0
fi

if [ "$1" == "all" ]; then
  echo -e "${RED}WARNING: This will delete ALL configuration profiles, local databases, and custom branding assets for all apps.${NC}"
  read -p "Are you sure you want to proceed? (y/N) " confirm
  if [[ "$confirm" =~ ^[yY]$ ]]; then
    # Reset all POS and system databases/profiles
    reset_app "agri_pos" "agri_pos"
    reset_app "pharma_pos" "pharma_pos"
    reset_app "supermarket_pos" "supermarket_pos"
    reset_app "produce_system" "produce_system"
    reset_app "car_sales_system" "car_sales_system"
    
    # Clean up Theye root folders
    rm -rf "$THEYE_ROOT/company" 2>/dev/null
    rm -rf "$THEYE_ROOT/data" 2>/dev/null
    
    echo -e "\n${GREEN}Successfully reset all products to fresh install state!${NC}"
  else
    echo -e "Operation cancelled."
  fi
else
  # Reset specific app
  case "$1" in
    agri_pos)
      reset_app "agri_pos" "agri_pos"
      ;;
    pharma_pos)
      reset_app "pharma_pos" "pharma_pos"
      ;;
    supermarket_pos)
      reset_app "supermarket_pos" "supermarket_pos"
      ;;
    produce_system)
      reset_app "produce_system" "produce_system"
      ;;
    car_sales_system)
      reset_app "car_sales_system" "car_sales_system"
      ;;
    *)
      echo -e "${RED}Unknown project name: $1${NC}"
      echo -e "Valid options are: agri_pos, pharma_pos, supermarket_pos, produce_system, car_sales_system, all"
      exit 1
      ;;
  esac
fi
