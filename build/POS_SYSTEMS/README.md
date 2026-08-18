# POS Systems

Planned and in-development Point-of-Sale systems for retail, inventory, and business operations.

## Existing Systems (in `/`)

- **Car Sales System** — Dealership inventory and sales management
- **Agri POS** — Agricultural produce and sales tracking
- **Pharma POS** — Pharmacy inventory with expiry management
- **Supermarket POS** — Retail checkout with barcode scanning
- **Produce System** — Farm/market inventory and truck ledgers

## New Systems (Planned)

[To be added via proposal process — see `../PROPOSALS/TEMPLATE.md`]

### Template: Adding a New POS System

1. Create proposal: `../PROPOSALS/[system-name]/PROPOSAL.md`
2. Update main roadmap: `../ROADMAP.md`
3. Once approved:
   - Create directory: `../../[system-name]/`
   - Create desktop app: `../../[system-name]/desktop_app/`
   - Create control app: `../../[system-name]/control_app/`
   - Create optional web: `../../website_template/` fork for customer site

### Technical Requirements

All POS systems follow this architecture:

```
new_pos_system/
├── pubspec.yaml              # Shared Flutter config
├── .metadata                 # Flutter version pin (must be 3.38.3)
├── desktop_app/
│   ├── pubspec.yaml
│   └── lib/main.dart
├── control_app/
│   ├── pubspec.yaml
│   └── lib/main.dart
├── shared/
│   ├── themes/              # Glass/liquid theme (linked from shared/)
│   └── models/              # Database models
└── README.md
```

**Stack:** Flutter (Windows/Linux desktop, Android/iOS mobile)  
**Database:** SQLite (offline) + Postgres (cloud sync via access_portal API)  
**Cloud:** Neon Postgres with per-client database provisioning  

### Setup Wizard Integration

Each system is customized via first-run questionnaire at `../../docs/QUESTIONNAIRE.md`:
- Company name, logo, branding
- Invoice/receipt formats
- User accounts and permissions
- Cloud sync credentials

---

See `../PROPOSALS/TEMPLATE.md` to propose a new system.
