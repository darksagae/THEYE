import type { Config } from "tailwindcss";

export default {
  content: ["./app/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        ink: "#1f2a1d",
        "ink-2": "#2d3a2a",
        "ink-hover": "#2a3827",
        body: "#4b5b47",
        heading: "#336443",
        accent: "#85AB8B",
        leaf: "#3d5638",
        "leaf-hover": "#2d4228",
        paper: "#f4f6f1",
        "paper-2": "#e9ede3",
      },
      fontFamily: {
        display: [
          '"Neue Haas Grotesk Display Pro 55 Roman"',
          '"Neue Haas Grotesk Text Pro"',
          '"Helvetica Neue"',
          "Helvetica",
          "Arial",
          "sans-serif",
        ],
      },
    },
  },
  plugins: [],
} satisfies Config;
