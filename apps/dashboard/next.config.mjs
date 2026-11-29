export default {
  output: "standalone",
  agentRules: false,
  devIndicators: false,
  async redirects() {
    return [
      { source: "/welcome", destination: "/", permanent: true },
      { source: "/account", destination: "/dashboard/devices", permanent: true },
      { source: "/:section(partners|devices|privacy)", destination: "/dashboard/:section", permanent: true },
    ];
  },
  async rewrites() {
    return [
      {
        source: "/api/:path*",
        destination:
          (process.env.API_ORIGIN || "http://127.0.0.1:3001") + "/api/:path*",
      },
    ];
  },
};
