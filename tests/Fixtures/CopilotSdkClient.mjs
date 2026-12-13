// Creates the CopilotClient for the SDK package a fixture loaded. SDK 2.0, which
// VS Code 1.150 bundles, renamed the stdio factory, requires a client mode, and
// nests the runtime's home and the GitHub settings. Its factory tells the
// versions apart, so SDK 1.x keeps the options it was proven with.
//
// The SDK 2.0 options follow what VS Code's agent host passes for a local
// workspace: mode coding-agent, no logged-in user, a spawned stdio runtime.

export function isSdk2(RuntimeConnection) {
    return typeof RuntimeConnection.forSpawnedStdio === 'function';
}

export function createCopilotClient({ CopilotClient, RuntimeConnection }, { runtimePath, copilotHome, workspace }) {
    if (isSdk2(RuntimeConnection)) {
        return new CopilotClient({
            mode: 'coding-agent',
            runtime: RuntimeConnection.forSpawnedStdio({ path: runtimePath, baseDirectory: copilotHome, workingDirectory: workspace }),
            github: { useLoggedInUser: false },
            observability: { logLevel: 'error' },
        });
    }

    return new CopilotClient({
        connection: RuntimeConnection.forStdio({ path: runtimePath }),
        baseDirectory: copilotHome,
        useLoggedInUser: false,
        logLevel: 'error',
        workingDirectory: workspace,
    });
}
