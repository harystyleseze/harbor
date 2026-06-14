/** @type {import('tailwindcss').Config} */
export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        ink: {
          950: "#060d18",
          900: "#0a1526",
          800: "#102036",
          700: "#1a2f4a",
          600: "#27425f",
        },
        brass: {
          300: "#e8c98a",
          400: "#d9af5f",
          500: "#c69540",
          600: "#a87b2d",
        },
        calm: "#3ddc97",
        storm: "#ff5d5d",
        squall: "#ffb454",
        foam: "#e9f1f7",
        mist: "#8fa6bc",
      },
      fontFamily: {
        display: ["Fraunces", "serif"],
        mono: ["'IBM Plex Mono'", "monospace"],
      },
    },
  },
  plugins: [],
};
