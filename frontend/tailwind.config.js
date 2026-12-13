/** @type {import('tailwindcss').Config} */
export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        canvas: "var(--color-canvas)",
        surface: "var(--color-surface)",
        ink: "var(--color-ink)",
        muted: "var(--color-muted)",
        primary: {
          DEFAULT: "var(--color-primary)",
          hover: "var(--color-primary-hover)"
        },
        divider: "var(--color-divider)",
        "input-border": "var(--color-input-border)",
        success: "var(--color-success)",
        warning: "var(--color-warning)",
        danger: "var(--color-danger)"
      },
      fontFamily: {
        sans: ["Inter", "system-ui", "-apple-system", "sans-serif"],
        display: ["Manrope", "Inter", "system-ui", "sans-serif"]
      },
      fontSize: {
        "page-title": ["2rem", { lineHeight: "2.5rem", fontWeight: "700" }],
        "section-heading": ["1.375rem", { lineHeight: "1.875rem", fontWeight: "600" }],
        "event-name": ["1.125rem", { lineHeight: "1.625rem", fontWeight: "600" }],
        body: ["1rem", { lineHeight: "1.5rem", fontWeight: "400" }],
        label: ["0.875rem", { lineHeight: "1.25rem", fontWeight: "500" }],
        meta: ["0.875rem", { lineHeight: "1.25rem", fontWeight: "400" }]
      },
      borderRadius: {
        card: "10px",
        control: "6px"
      }
    }
  },
  plugins: []
};
