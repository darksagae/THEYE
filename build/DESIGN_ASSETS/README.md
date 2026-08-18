# Design Assets & References

Mockups, wireframes, reference images, branding guidelines, and UX research for planned software.

## Organization

```
DESIGN_ASSETS/
├── README.md                    # This file
├── [software-name]/
│   ├── mockups/                # Figma links, screenshots
│   ├── wireframes/             # Flow diagrams, wireframes
│   ├── reference/              # Competitor screenshots, inspiration
│   ├── research/               # User interviews, surveys, feedback
│   └── README.md               # Overview & notes
└── SHARED/
    ├── THEYE_BRANDING.md       # Brand guidelines for white-label
    ├── COMPONENT_LIBRARY.md    # Reusable UI components
    ├── ICON_SETS.md            # Icon packs and sources
    └── TYPOGRAPHY.md           # Font stacks, scales
```

## How to Add Design Assets

1. **For a new software proposal:**
   - Create `[software-name]/` folder
   - Store mockup links in `mockups/README.md`
   - Add wireframes to `wireframes/`
   - Link reference images to `reference/`
   - Document user research in `research/`

2. **Update the proposal:**
   - Link to `DESIGN_ASSETS/[software-name]/` in the proposal document
   - Reference specific mockups in acceptance criteria

3. **Share with team:**
   - Use Figma for live design collaboration
   - Store final exports and screenshots in this folder
   - Document design decisions and rationale

## Branding & White-Label Guidelines

### Glass/Liquid Theme
All THEYE products use the unified glass-morphism theme (`shared/themes/`):
- Frosted glass backgrounds with backdrop blur
- Soft gradients and subtle animations
- Dark mode optimized (neutral-950 base)
- Consistent spacing and typography

### Customization by Customer
Each customer can override:
- **Logo:** Brand identity
- **Colors:** Primary/secondary palette
- **Fonts:** Headline vs. body
- **Invoice formats:** Receipts, reports, documents

These are set via the setup questionnaire (`../../docs/QUESTIONNAIRE.md`).

## Design System

### Component Library
- **Buttons:** Primary, secondary, danger, outline
- **Forms:** Input, select, checkbox, radio, toggle
- **Cards:** Product, feature, stat cards
- **Modals:** Alert, confirmation, form modals
- **Tables:** Data tables with sorting/pagination
- **Navigation:** Sidebar, top nav, breadcrumbs
- **Status indicators:** Badges, progress, alerts

### Spacing Scale
```
xs: 4px    (0.25rem)
sm: 8px    (0.5rem)
md: 16px   (1rem)
lg: 24px   (1.5rem)
xl: 32px   (2rem)
2xl: 48px  (3rem)
3xl: 64px  (4rem)
```

### Typography
- **Headlines:** Serif italic for branding, sans-serif for sections
- **Body:** Light weight, high contrast on dark backgrounds
- **Mono:** Code snippets, data, technical info

### Colors
```
Primary:     Violet/Blue gradient
Accent:      White/Glass overlay
Background:  #0a0a0a (neutral-950)
Text:        #ffffff, #e5e7eb (neutral-200)
Borders:     rgba(255,255,255,0.1)
```

## Prototyping & Testing

### Figma Workspace
- Link to Figma file: [TBD]
- Shared with: 7void team + select stakeholders
- Components synced to code via Storybook

### User Testing
- Schedule feedback sessions with target users
- Document pain points and feature requests
- Iterate on designs before development

### Accessibility
- [ ] WCAG 2.1 AA compliance
- [ ] Keyboard navigation
- [ ] Screen reader testing
- [ ] Color contrast ratios (4.5:1 minimum)

---

## Reference Materials

### Competitor Analysis
- [Links to competitor sites/apps]

### User Research
- [Links to user interviews, surveys, feedback]

### Inspiration
- [Design inspiration boards, articles, case studies]

---

## Questions?

Contact: [Design lead/Owner]
Last Updated: 2026-08-18
