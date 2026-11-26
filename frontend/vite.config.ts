import { defineConfig, type Plugin } from "vite";
import vinext from "vinext";
import { cloudflare } from "@cloudflare/vite-plugin";

/** Loads GLSL/vertex/fragment shader files as raw string default exports, matching next.config.mjs. */
function flapShaderSourcePlugin(): Plugin {
  return {
    name: "flap-shader-source",
    transform(code, id) {
      const cleanId = id.split("?")[0];
      if (/\.(glsl|vert|frag)$/i.test(cleanId)) {
        return {
          code: `export default ${JSON.stringify(code)};`,
          map: null,
        };
      }
      return null;
    },
  };
}

export default defineConfig({
  assetsInclude: [
    /\.(mp3|wav|ogg|m4a|aac|glb|gltf|bin|ktx2|basis|hdr|exr)$/i,
  ],
  plugins: [
    flapShaderSourcePlugin(),
    vinext(),
    cloudflare({
      viteEnvironment: {
        name: "rsc",
        childEnvironments: ["ssr"],
      },
    }),
  ],
});
