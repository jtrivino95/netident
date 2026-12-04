import Gio from 'gi://Gio';

Gio._promisify(Gio.Subprocess.prototype, 'communicate_utf8_async');

// FortiClient brings up an `fctvpn…` tun device (SSL VPN) or a `pppN`
// device (older SSL/IPsec clients). Neither is managed by NetworkManager.
const FORTICLIENT_LINK_RE = /^\d+:\s+(fctvpn[^:@]+|ppp\d+):/m;

const NSDIAG = '/opt/netskope/stagent/nsdiag';
const NSCLIENT = '/opt/netskope/stagent/nsclient';

const SIGTERM = 15;

/**
 * Detect VPN clients that NetworkManager does not know about.
 *
 * Every probe runs asynchronously through `timeout 2 …`, so the worst case
 * is a few seconds and GNOME Shell never blocks. Missing binaries, errors
 * and cancellation simply count as "not active".
 *
 * @param {Gio.Cancellable|null} cancellable - cancel to stop the probes
 * @returns {Promise<string[]>} e.g. ['FortiClient', 'Netskope (NPA)'] or []
 */
export async function detectCustomVpns(cancellable = null) {
    try {
        const [forti, netskope] = await Promise.all([
            _detectFortiClient(cancellable),
            _detectNetskope(cancellable),
        ]);
        return [forti, netskope].filter(Boolean);
    } catch (e) {
        return [];
    }
}

async function _detectFortiClient(cancellable) {
    const stdout = await _runWithFallback([
        ['timeout', '2', 'ip', '-o', 'link', 'show', 'up'],
        ['timeout', '2', '/usr/sbin/ip', '-o', 'link', 'show', 'up'],
    ], null, cancellable);

    return FORTICLIENT_LINK_RE.test(stdout) ? 'FortiClient' : '';
}

async function _detectNetskope(cancellable) {
    // Fast path: Netskope Private Access tunnel state
    const nsdiag = await _run(['timeout', '2', NSDIAG, '-n'], null, cancellable);
    if (nsdiag.stdout.includes('NPA status is Connected'))
        return 'Netskope (NPA)';

    if (cancellable?.is_cancelled())
        return '';

    // Fallback: the interactive client reports the steering state
    const stdout = await _runWithFallback([
        ['timeout', '2', 'nsclient'],
        ['timeout', '2', NSCLIENT],
    ], 'show-status\nquit\n', cancellable);

    return stdout.includes('Internet Security Enabled') ? 'Netskope' : '';
}

/**
 * Try each argv in turn until one succeeds with output.
 *
 * @returns {Promise<string>} stdout of the first usable run, or ''
 */
async function _runWithFallback(candidates, input, cancellable) {
    for (const argv of candidates) {
        if (cancellable?.is_cancelled())
            return '';
        const {success, stdout} = await _run(argv, input, cancellable);
        if (success || stdout)
            return stdout;
    }
    return '';
}

/**
 * Run a command and collect its output without ever throwing.
 *
 * On cancellation the process gets SIGTERM rather than SIGKILL, because
 * `timeout` forwards SIGTERM to its child while SIGKILL would orphan it.
 */
async function _run(argv, input = null, cancellable = null) {
    let cancelId = 0;
    try {
        const proc = Gio.Subprocess.new(argv,
            Gio.SubprocessFlags.STDIN_PIPE |
            Gio.SubprocessFlags.STDOUT_PIPE |
            Gio.SubprocessFlags.STDERR_PIPE);

        if (cancellable)
            cancelId = cancellable.connect(() => proc.send_signal(SIGTERM));

        const [stdout] = await proc.communicate_utf8_async(input, cancellable);
        return {success: proc.get_successful(), stdout: stdout || ''};
    } catch (e) {
        // Binary missing, permission denied, or cancelled
        return {success: false, stdout: ''};
    } finally {
        if (cancelId)
            cancellable.disconnect(cancelId);
    }
}
