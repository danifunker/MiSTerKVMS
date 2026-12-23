namespace MiSTerKVMS.Core;

/// <summary>
/// PiKVM logins in Windows Credential Manager (one generic credential per
/// PiKVM address: the username, a line break, the password). The core never
/// stores them: it gets them in memory with "setPikvmCredentials" before it
/// opens a PiKVM (docs/PIKVM.md).
/// </summary>
public static class PiKvmLogins
{
    private const string Prefix = "MiSTerKVMS PiKVM/";
    public const string DefaultUser = "admin";

    /// <summary>The key a PiKVM is filed under: its address, as the core keys it.</summary>
    public static string Key(string address)
    {
        var a = address.Trim();
        foreach (var p in new[] { "pikvm-ssh://", "pikvm://", "https://", "http://" })
        {
            if (!a.StartsWith(p, StringComparison.OrdinalIgnoreCase)) continue;
            a = a[p.Length..];
            break;
        }
        return a.TrimEnd('/').ToLowerInvariant();
    }

    public static (string User, string Password) Load(string address)
    {
        var text = JetKvmPasswords.LoadSecret(Prefix + Key(address));
        int split = text.IndexOf('\n');
        return split < 0 ? (DefaultUser, "") : (text[..split], text[(split + 1)..]);
    }

    /// <summary>Save (or, without a password, delete) the login and hand it to the core.</summary>
    public static void Save(KvmsCore core, string address, string user, string password)
    {
        user = user.Trim();
        if (user.Length == 0) user = DefaultUser;
        JetKvmPasswords.SaveSecret(Prefix + Key(address), user, password.Length == 0 ? "" : $"{user}\n{password}");
        Hand(core, address, user, password);
    }

    /// <summary>At start-up and when hosts change: the core gets every PiKVM
    /// login the hosts need.</summary>
    public static void HandTo(KvmsCore core, IEnumerable<HostProfile> profiles)
    {
        foreach (var address in profiles.Select(p => p.PiKvmAddress).OfType<string>().Distinct())
        {
            var (user, password) = Load(address);
            Hand(core, address, user, password);
        }
    }

    private static void Hand(KvmsCore core, string address, string user, string password)
    {
        try
        {
            core.Call("setPikvmCredentials", new { address = Key(address), user, password });
        }
        catch (CoreException e)
        {
            Log.Write($"setPikvmCredentials: {e.Message}");
        }
    }
}
