using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Threading.Tasks;

/// The Fireball server: one that this app started, or that was already running.
sealed class Server : IDisposable
{
    const int port = 4634;
    public static readonly string Url = "http://127.0.0.1:" + port + "/";

    // Old computers can take a while.
    static readonly TimeSpan startLimit = TimeSpan.FromSeconds(60);

    /// Null if it was already running.
    readonly Process process;
    readonly IntPtr job;

    Server(Process process)
    {
        this.process = process;
        if (process != null) { job = KillOnExitJob(process); }
    }

    public static async Task<Server> Start()
    {
        using (var handler = new HttpClientHandler { UseProxy = false })
        using (var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(2) })
        {
            if (await IsRunning(client)) { return new Server(null); }

            var file = Path.Combine(Program.Runtime, "fireball.exe");
            // Such as when it's opened from inside the zip.
            if (!File.Exists(file))
            {
                throw new Exception(
                    "Some of Fireball's files are missing.\n"
                    + "Extract the whole zip, then open Fireball again.");
            }
            var process = Process.Start(new ProcessStartInfo
            {
                FileName = file,
                Arguments = "start",
                UseShellExecute = false,
                CreateNoWindow = true,
            });
            var server = new Server(process);
            var clock = Stopwatch.StartNew();
            while (!await IsRunning(client))
            {
                if (process.HasExited || clock.Elapsed > startLimit)
                {
                    server.Dispose();
                    throw new Exception("Fireball couldn't start. Its log might say why:\n"
                        + Path.Combine(LogFolder, "fireball.log"));
                }
                await Task.Delay(100);
            }
            return server;
        }
    }

    public static string LogFolder
    {
        get
        {
            var data = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            return Path.Combine(data, "fireball");
        }
    }

    static async Task<bool> IsRunning(HttpClient client)
    {
        // Windows takes about 2 seconds to refuse a connection.
        var listeners = IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners();
        if (!listeners.Any(x => x.Port == port)) { return false; }
        try
        {
            var response = await client.GetStringAsync(Url + "api/hello");
            return response.Contains("\"fireball\"");
        }
        catch (HttpRequestException) { return false; }
        catch (TaskCanceledException) { return false; }
    }

    public void Dispose()
    {
        if (process == null) { return; }
        try
        {
            process.Kill();
            process.WaitForExit(5000);
        }
        catch (InvalidOperationException) { } // It already exited.
        CloseHandle(job);
    }

    // Stopping the server if this app crashes:

    /// Windows closes the job when this app ends, however that happens, and
    /// that ends the server.
    static IntPtr KillOnExitJob(Process process)
    {
        const int extendedLimits = 9;
        const uint killOnClose = 0x2000;
        var job = CreateJobObject(IntPtr.Zero, null);
        var limits = new ExtendedLimits();
        limits.Basic.LimitFlags = killOnClose;
        SetInformationJobObject(job, extendedLimits, ref limits, Marshal.SizeOf(limits));
        AssignProcessToJobObject(job, process.Handle);
        return job;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct BasicLimits
    {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct ExtendedLimits
    {
        public BasicLimits Basic;
        public ulong ReadOperations, WriteOperations, OtherOperations;
        public ulong ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemory, PeakJobMemory;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr CreateJobObject(IntPtr attributes, string name);

    [DllImport("kernel32.dll")]
    static extern bool SetInformationJobObject(
        IntPtr job, int type, ref ExtendedLimits limits, int size);

    [DllImport("kernel32.dll")]
    static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);

    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);
}
