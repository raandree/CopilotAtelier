// A scripted OpenAI-compatible model on loopback, for copilot -p runs that
// must make no model request anywhere else. Trimmed from the fake model of
// briefs 07 and 20.
//
// Usage: node ScriptedModel.mjs <script.json> <port-file> <request-log.jsonl>
// The script is a JSON array of replies, one per request that offers tools:
//   { "shell": "<command>" }   calls the shell tool the request offers, filling its required arguments
//   { "toolCall": { "name": "...", "arguments": { ... } } }
//   { "text": "final answer" }
// A request that offers no tools gets a short text reply and consumes nothing.
// Every request is logged with the text of its messages, so a test reads what
// each tool call returned to the model.
import { createServer } from 'node:http';
import { appendFileSync, readFileSync, writeFileSync } from 'node:fs';

const [scriptPath, portFile, requestLog] = process.argv.slice(2);
const script = JSON.parse(readFileSync(scriptPath, 'utf8'));
let next = 0;
let requestCount = 0;

function textOf(content) {
    if (typeof content === 'string') {
        return content;
    }
    if (Array.isArray(content)) {
        return content.map((part) => (typeof part === 'string' ? part : part?.text ?? '')).join('');
    }
    return content == null ? '' : JSON.stringify(content);
}

function toolName(tool) {
    return tool.function?.name ?? tool.name;
}

function shellCall(tools, command) {
    const tool = ['powershell', 'bash', 'shell'].map((name) => tools.find((t) => toolName(t) === name)).find(Boolean);
    if (!tool) {
        return { text: 'No shell tool was offered.' };
    }
    const fn = tool.function ?? tool;
    const args = { command, description: 'Scripted shell command' };
    for (const name of fn.parameters?.required ?? []) {
        if (name in args) continue;
        const schema = fn.parameters?.properties?.[name] ?? {};
        if (schema.enum?.length) args[name] = schema.enum.includes('sync') ? 'sync' : schema.enum[0];
        else if (schema.type === 'number' || schema.type === 'integer') args[name] = 30;
        else if (schema.type === 'boolean') args[name] = false;
        else args[name] = 'scripted';
    }
    return { toolCall: { name: fn.name, arguments: args } };
}

function replyFor(body) {
    const tools = body.tools ?? [];
    if (tools.length === 0) {
        return { text: 'Summary.' };
    }
    const step = next < script.length ? script[next++] : { text: 'Done.' };
    return step.shell ? shellCall(tools, step.shell) : step;
}

function write(response, body, reply) {
    const base = { id: `chatcmpl-${requestCount}`, created: 0, model: body.model ?? 'scripted-model' };
    const usage = { prompt_tokens: 1000, completion_tokens: 10, total_tokens: 1010 };
    const toolCall = reply.toolCall
        ? { id: `call_${requestCount}`, type: 'function', function: { name: reply.toolCall.name, arguments: JSON.stringify(reply.toolCall.arguments ?? {}) } }
        : null;
    const message = toolCall ? { role: 'assistant', content: null, tool_calls: [toolCall] } : { role: 'assistant', content: reply.text };
    const finishReason = toolCall ? 'tool_calls' : 'stop';

    if (!body.stream) {
        response.writeHead(200, { 'content-type': 'application/json' });
        response.end(JSON.stringify({ ...base, object: 'chat.completion', choices: [{ index: 0, message, finish_reason: finishReason }], usage }));
        return;
    }

    response.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache', connection: 'keep-alive' });
    const chunk = (choices, extra = {}) => response.write(`data: ${JSON.stringify({ ...base, object: 'chat.completion.chunk', choices, ...extra })}\n\n`);
    if (toolCall) {
        chunk([{ index: 0, delta: { role: 'assistant', content: null, tool_calls: [{ index: 0, id: toolCall.id, type: 'function', function: { name: toolCall.function.name, arguments: '' } }] }, finish_reason: null }]);
        chunk([{ index: 0, delta: { tool_calls: [{ index: 0, function: { arguments: toolCall.function.arguments } }] }, finish_reason: null }]);
    } else {
        chunk([{ index: 0, delta: { role: 'assistant', content: reply.text }, finish_reason: null }]);
    }
    chunk([{ index: 0, delta: {}, finish_reason: finishReason }]);
    chunk([], { usage });
    response.write('data: [DONE]\n\n');
    response.end();
}

const server = createServer((request, response) => {
    let raw = '';
    request.setEncoding('utf8');
    request.on('data', (part) => (raw += part));
    request.on('end', () => {
        if (request.method === 'GET' && request.url.endsWith('/models')) {
            response.writeHead(200, { 'content-type': 'application/json' });
            response.end(JSON.stringify({ object: 'list', data: [{ id: 'scripted-model', object: 'model', created: 0, owned_by: 'scripted' }] }));
            return;
        }
        let body = {};
        try {
            body = raw ? JSON.parse(raw) : {};
        } catch {
            body = {};
        }
        requestCount++;
        const reply = replyFor(body);
        appendFileSync(requestLog, JSON.stringify({
            n: requestCount,
            tools: (body.tools ?? []).map(toolName),
            messages: (body.messages ?? []).map((m) => ({ role: m.role, text: textOf(m.content) })),
        }) + '\n');
        write(response, body, reply);
    });
});

server.listen(0, '127.0.0.1', () => {
    writeFileSync(portFile, String(server.address().port));
});

// No case needs more than ten minutes.
setTimeout(() => process.exit(0), 600000).unref();
