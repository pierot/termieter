import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// The bash rules of opencode.jsonc: ask before a commit or a push, deny "rm -rf".
const ASK = ["git commit", "git push"];
const DENY = ["rm -rf"];

export default function (pi: ExtensionAPI) {
  pi.on("tool_call", async (event, ctx) => {
    if (event.toolName !== "bash") return undefined;
    const command = event.input.command as string;

    const denied = DENY.find((text) => command.includes(text));
    if (denied) return { block: true, reason: `"${denied}" is not allowed.` };

    const asked = ASK.find((text) => command.includes(text));
    if (!asked) return undefined;
    // Print mode and JSON mode have no dialog.
    if (!ctx.hasUI) return { block: true, reason: `"${asked}" needs the approval of the user. This mode has no dialog.` };
    const allowed = await ctx.ui.confirm(`Allow ${asked}?`, command);
    return allowed ? undefined : { block: true, reason: "The user did not allow the command." };
  });
}
