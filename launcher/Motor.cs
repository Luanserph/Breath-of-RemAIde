// O trabalho do launcher: conferir o disco, baixar o que falta, montar o jogo
// e abrir. A janela fica em Janela.cs. C# 5, .NET Framework 4.5 (ja vem no
// Windows 10 e 11).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;

// Um problema que a pessoa pode resolver: a mensagem ja diz como.
class Aviso : Exception { public Aviso(string m) : base(m) { } }

partial class Motor {
	const string OdinUrl = "https://github.com/odin-lang/Odin/releases/download/dev-2026-10/odin-windows-amd64-dev-2026-10.zip";
	const string OdinSha = "b6b2e426a8b6f147b74ec7e18bef8df27cf40fe16193159df7ca09a0cc0c2011";
	const string VsUrl = "https://aka.ms/vs/17/release/vs_BuildTools.exe";
	const string VsPedacos = "--passive --wait --norestart --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621";
	const string ExeSha = "4a658dca8775b569ae876ceecf5742b46eecff58"; // SLUS_013.24, o americano original
	const string Imagem = "Breath of Fire IV (Track 1).bin";
	const string Lista = ".remake-arquivos", Marca = ".remake-versao";
	public const int Setor = 2352;

	public readonly string Base, Jogo, Ferramentas, Registro;
	public string Disco; // o .bin escolhido, ainda nao copiado
	public Action<int, double, string> Diga = delegate { }; // passo, fracao (-1: sem medida), texto
	volatile bool parar;
	Process rodando;

	public Motor(string pasta) {
		Base = pasta;
		Jogo = Path.Combine(pasta, "bof4-recomp");
		Ferramentas = Path.Combine(pasta, "ferramentas");
		Registro = Path.Combine(pasta, "instalacao.txt");
	}

	static string T(string pt, string en) { return Idioma.T(pt, en); }

	// ---- o que ja existe

	static string Le(string f) { try { return File.ReadAllText(f).Trim(); } catch (IOException) { return ""; } }
	public string VersaoNova { get { return Le(Path.Combine(Base, "versao.txt")); } }
	public string VersaoInstalada { get { return File.Exists(Exe) ? Le(Path.Combine(Jogo, Marca)) : ""; } }
	string Exe { get { return Path.Combine(Jogo, "port", "bof4.exe"); } }
	string DiscoNoJogo { get { return Path.Combine(Jogo, Imagem); } }
	public bool TemDisco { get { return File.Exists(DiscoNoJogo) || Disco != null; } }
	public bool TemOdin { get { return Odin() != null; } }
	public bool TemCompilador { get { return VcVars() != null; } }

	string Odin() {
		foreach (string raiz in new[] { Ferramentas, Base }) {
			if (!Directory.Exists(raiz)) continue;
			foreach (string d in Directory.GetDirectories(raiz, "odin*")) {
				if (File.Exists(Path.Combine(d, "odin.exe"))) return d;
				foreach (string e in Directory.GetDirectories(d)) if (File.Exists(Path.Combine(e, "odin.exe"))) return e;
			}
		}
		return null;
	}

	static string VcVars() {
		string pf = Environment.GetEnvironmentVariable("ProgramFiles(x86)");
		if (string.IsNullOrEmpty(pf)) return null;
		string vsw = Path.Combine(pf, "Microsoft Visual Studio", "Installer", "vswhere.exe");
		if (!File.Exists(vsw)) return null;
		var p = Process.Start(new ProcessStartInfo(vsw, "-latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath") {
			UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.Default });
		string dir = p.StandardOutput.ReadLine();
		p.WaitForExit();
		if (string.IsNullOrEmpty(dir)) return null;
		string bat = Path.Combine(dir.Trim(), "VC", "Auxiliary", "Build", "vcvars64.bat");
		return File.Exists(bat) ? bat : null;
	}

	// ---- o disco

	// Uma imagem solta na pasta, para quem ja a deixou ao lado.
	public void ProcuraDisco() {
		if (TemDisco) return;
		foreach (string d in new[] { Path.Combine(Base, "disco"), Base }) {
			if (!Directory.Exists(d)) continue;
			foreach (string f in Directory.GetFiles(d, "*.bin")) {
				if (new FileInfo(f).Length < 400L << 20) continue;
				try { Disco = Confere(f); return; } catch (Aviso) { } catch (IOException) { }
			}
		}
	}

	// O .bin que serve, a partir de um .bin ou .cue; Aviso com o motivo se nao serve.
	public static string Confere(string arquivo) {
		if (arquivo.EndsWith(".cue", StringComparison.OrdinalIgnoreCase)) {
			string achado = null;
			foreach (string l in File.ReadAllLines(arquivo)) {
				int a = l.IndexOf('"'), b = l.LastIndexOf('"');
				if (l.TrimStart().StartsWith("FILE", StringComparison.OrdinalIgnoreCase) && b > a) { achado = Path.Combine(Path.GetDirectoryName(arquivo), l.Substring(a + 1, b - a - 1)); break; }
			}
			if (achado == null || !File.Exists(achado)) throw new Aviso(T("O .cue aponta para um .bin que não está na mesma pasta. Escolha o .bin.", "The .cue names a .bin that is not in the same folder. Choose the .bin."));
			arquivo = achado;
		}
		using (var f = new FileStream(arquivo, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
			byte[] s = new byte[Setor];
			if (f.Length < 100L * Setor) throw new Aviso(T("Este arquivo é pequeno demais para ser o disco.", "This file is too small to be the disc."));
			LeSetor(f, 16, s);
			bool cru = s[0] == 0 && s[1] == 255 && s[10] == 255 && s[11] == 0;
			if (!cru) throw new Aviso(T("Esta imagem não serve: ela precisa ser um .bin completo (2352 bytes por setor). Um .iso perde o som e o filme. Copie o disco de novo em .bin e .cue.", "This image will not do: it must be a full .bin (2352 bytes a sector). An .iso loses the sound and the movie. Rip the disc again as .bin and .cue."));
			if (Encoding.ASCII.GetString(s, 25, 5) != "CD001") throw new Aviso(T("Não achei os arquivos do jogo nesta imagem. Se o disco tem mais de um .bin, escolha o da faixa 1.", "The game's files are not in this image. If the disc has more than one .bin, choose track 1's."));
			uint lba = BitConverter.ToUInt32(s, 24 + 158), tam = BitConverter.ToUInt32(s, 24 + 166);
			byte[] raiz = LeArquivo(f, lba, tam);
			string outro = null;
			for (int p = 0; p < raiz.Length; ) {
				int l = raiz[p];
				if (l == 0) { p = (p / 2048 + 1) * 2048; continue; }
				string nome = Encoding.ASCII.GetString(raiz, p + 33, raiz[p + 32]).Split(';')[0];
				if (nome == "SLUS_013.24") {
					byte[] exe = LeArquivo(f, BitConverter.ToUInt32(raiz, p + 2), BitConverter.ToUInt32(raiz, p + 10));
					if (Hex(SHA1.Create().ComputeHash(exe)) != ExeSha) throw new Aviso(T("É o jogo americano, mas o programa dele foi modificado, e o remake precisa do original. Traduções que só mexem nos textos funcionam.", "This is the US game, but its program was modified, and the remake needs the original. Translations that only change the text work."));
					return arquivo;
				}
				if (nome.Length == 11 && nome[0] == 'S' && nome[4] == '_') outro = nome;
				p += l;
			}
			throw new Aviso(outro != null
				? string.Format(T("Este disco é o {0}. O remake precisa da versão americana de PS1, SLUS-01324.", "This disc is {0}. The remake needs the US PS1 release, SLUS-01324."), outro.Replace("_", "-").Replace(".", ""))
				: T("Este disco não é o Breath of Fire IV.", "This disc is not Breath of Fire IV."));
		}
	}

	static void LeSetor(FileStream f, long lba, byte[] s) {
		f.Seek(lba * Setor, SeekOrigin.Begin);
		for (int n = 0; n < Setor; ) {
			int k = f.Read(s, n, Setor - n);
			if (k <= 0) throw new Aviso(T("A imagem do disco está cortada: falta um pedaço no fim.", "The disc image is cut short: its end is missing."));
			n += k;
		}
	}

	static byte[] LeArquivo(FileStream f, uint lba, uint tam) {
		if (tam > 16 << 20) throw new Aviso(T("A imagem do disco está danificada.", "The disc image is damaged."));
		byte[] d = new byte[tam], s = new byte[Setor];
		for (uint p = 0; p < tam; p += 2048) { LeSetor(f, lba + p / 2048, s); Array.Copy(s, 24, d, p, Math.Min(2048, tam - p)); }
		return d;
	}

	static string Hex(byte[] b) { return BitConverter.ToString(b).Replace("-", "").ToLowerInvariant(); }

	// ---- instalar e atualizar

	public void Pare() {
		parar = true;
		Process p = rodando;
		if (p == null) return;
		try { Process.Start(new ProcessStartInfo("taskkill", "/T /F /PID " + p.Id) { UseShellExecute = false, CreateNoWindow = true }).WaitForExit(); } catch (Exception) { }
	}
	void Continua() { if (parar) throw new OperationCanceledException(); }

	public void Instala() {
		parar = false;
		Anota("---- " + DateTime.Now.ToString("yyyy-MM-dd HH:mm") + " versao " + VersaoNova + " em " + Environment.OSVersion.VersionString);
		if (!Environment.Is64BitOperatingSystem) throw new Aviso(T("O remake precisa do Windows de 64 bits.", "The remake needs 64-bit Windows."));
		Pasta();
		if (!TemDisco) throw new Aviso(T("Escolha primeiro o disco do jogo.", "Choose the game's disc first."));
		if (!TemOdin) BaixaOdin();
		Continua();
		if (!TemCompilador) BaixaCompilador();
		Continua();
		Codigo();
		CopiaDisco();
		Extras();
		Monta();
		Artes();
		Diga(4, 1, T("Pronto.", "Done."));
	}

	void Pasta() {
		try {
			string t = Path.Combine(Base, ".teste");
			File.WriteAllText(t, "");
			File.Delete(t);
		} catch (UnauthorizedAccessException) {
			throw new Aviso(T("O Windows não deixa gravar nesta pasta. Mova a pasta do Breath of Embers para Documentos ou para outro disco, fora de Arquivos de Programas.", "Windows does not allow writing to this folder. Move the Breath of Embers folder to Documents or another drive, outside Program Files."));
		}
		if (Base.IndexOf(Path.GetTempPath().TrimEnd('\\'), StringComparison.OrdinalIgnoreCase) >= 0)
			throw new Aviso(T("Extraia o .zip inteiro para uma pasta antes de abrir o launcher.", "Extract the whole .zip to a folder before opening the launcher."));
		if (!Directory.Exists(Path.Combine(Base, "fonte")) && !File.Exists(Path.Combine(Base, "fonte.zip")))
			throw new Aviso(T("Faltam arquivos ao lado do launcher. Extraia o .zip inteiro e abra de novo.", "Files are missing next to the launcher. Extract the whole .zip and open it again."));
		long precisa = (TemCompilador ? 0L : 8L) + (TemArtes ? 4L : 6L) << 30;
		long livre = new DriveInfo(Path.GetPathRoot(Base)).AvailableFreeSpace;
		if (livre < precisa) throw new Aviso(string.Format(T("Falta espaço no disco: são precisos uns {0} GB livres e há {1}.", "Not enough disk space: about {0} GB are needed and {1} are free."), precisa >> 30, livre >> 30));
		if (File.Exists(Exe)) {
			try { using (new FileStream(Exe, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) { } } catch (IOException) { throw new Aviso(T("O jogo está aberto. Feche e tente de novo.", "The game is running. Close it and try again.")); }
		}
	}

	void BaixaOdin() {
		Directory.CreateDirectory(Ferramentas);
		string zip = Path.Combine(Ferramentas, "odin.zip");
		Baixa(OdinUrl, zip, 1, T("Baixando o Odin", "Downloading Odin"));
		Diga(1, -1, T("Conferindo o Odin", "Checking Odin"));
		using (var f = File.OpenRead(zip)) if (Hex(SHA256.Create().ComputeHash(f)) != OdinSha) { f.Close(); File.Delete(zip); throw new Aviso(T("O download do Odin veio com defeito. Tente de novo.", "Odin's download came through damaged. Try again.")); }
		string parte = Path.Combine(Ferramentas, "extraindo");
		if (Directory.Exists(parte)) Directory.Delete(parte, true);
		Extrai(zip, parte, 1, T("Extraindo o Odin", "Extracting Odin"));
		Directory.Move(parte, Path.Combine(Ferramentas, "odin"));
		File.Delete(zip);
	}

	void BaixaCompilador() {
		Directory.CreateDirectory(Ferramentas);
		string exe = Path.Combine(Ferramentas, "vs_BuildTools.exe");
		Baixa(VsUrl, exe, 2, T("Baixando o instalador da Microsoft", "Downloading Microsoft's installer"));
		if (!Assinatura.Vale(exe)) { File.Delete(exe); throw new Aviso(T("O instalador baixado não tem a assinatura da Microsoft. Tente de novo.", "The installer that was downloaded is not signed by Microsoft. Try again.")); }
		Diga(2, -1, T("Instalando o compilador. Aceite o pedido do Windows; a janela da Microsoft mostra o andamento.", "Installing the compiler. Accept Windows's prompt; Microsoft's window shows the progress."));
		try {
			var p = Process.Start(new ProcessStartInfo(exe, VsPedacos) { UseShellExecute = true, Verb = "runas" });
			p.WaitForExit();
			Anota("vs_BuildTools saiu com " + p.ExitCode);
			if (p.ExitCode == 3010 && !TemCompilador) throw new Aviso(T("O Windows precisa reiniciar para terminar de instalar o compilador. Depois, abra o launcher de novo.", "Windows must restart to finish installing the compiler. Then open the launcher again."));
		} catch (System.ComponentModel.Win32Exception) {
			throw new Aviso(T("O compilador não foi instalado, porque o pedido do Windows não foi aceito. Sem ele não dá para montar o jogo.", "The compiler was not installed, because Windows's prompt was not accepted. The game cannot be built without it."));
		}
		if (!TemCompilador) throw new Aviso(T("O compilador da Microsoft não terminou de instalar. Tente de novo.", "Microsoft's compiler did not finish installing. Try again."));
	}

	// O codigo desta versao por cima do instalado: so o que mudou e regravado, e
	// o que esta versao nao tem mais sai. Saves, ajustes e fotos nao sao tocados.
	void Codigo() {
		Diga(3, -1, T("Preparando os arquivos", "Preparing the files"));
		string fonte = Path.Combine(Base, "fonte"), zip = Path.Combine(Base, "fonte.zip"), solta = null;
		if (File.Exists(zip)) {
			solta = Path.Combine(Base, ".fonte");
			if (Directory.Exists(solta)) Directory.Delete(solta, true);
			Extrai(zip, solta, 3, T("Preparando os arquivos", "Preparing the files"));
			fonte = solta;
		}
		var novos = new List<string>();
		foreach (string f in Directory.GetFiles(fonte, "*", SearchOption.AllDirectories)) {
			string r = f.Substring(fonte.Length + 1);
			novos.Add(r);
			string alvo = Path.Combine(Jogo, r);
			if (!Igual(f, alvo)) { Directory.CreateDirectory(Path.GetDirectoryName(alvo)); File.Copy(f, alvo, true); }
		}
		var tem = new HashSet<string>(novos, StringComparer.OrdinalIgnoreCase);
		var antes = new List<string>();
		string lista = Path.Combine(Jogo, Lista);
		if (File.Exists(lista)) antes.AddRange(File.ReadAllLines(lista));
		else foreach (string d in new[] { Path.Combine("port", "src", "qol"), Path.Combine("port", "src", "scene"), Path.Combine("ps-recomp", "psx") }) {
			string c = Path.Combine(Jogo, d);
			if (Directory.Exists(c)) foreach (string f in Directory.GetFiles(c, "*", SearchOption.AllDirectories)) antes.Add(f.Substring(Jogo.Length + 1));
		}
		foreach (string r in antes) {
			string f = Path.GetFullPath(Path.Combine(Jogo, r));
			if (r != "" && !tem.Contains(r) && f.StartsWith(Jogo + Path.DirectorySeparatorChar) && File.Exists(f)) File.Delete(f);
		}
		File.WriteAllLines(lista, novos.ToArray());
		if (solta != null) Directory.Delete(solta, true);
	}

	static bool Igual(string a, string b) {
		var x = new FileInfo(a); var y = new FileInfo(b);
		if (!y.Exists || x.Length != y.Length) return false;
		byte[] m = File.ReadAllBytes(a), n = File.ReadAllBytes(b);
		for (int i = 0; i < m.Length; i++) if (m[i] != n[i]) return false;
		return true;
	}

	void CopiaDisco() {
		if (!File.Exists(DiscoNoJogo)) {
			string parte = DiscoNoJogo + ".parte";
			using (var de = new FileStream(Disco, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
			using (var para = File.Create(parte)) {
				byte[] b = new byte[4 << 20];
				for (int n; (n = de.Read(b, 0, b.Length)) > 0; ) { Continua(); para.Write(b, 0, n); Diga(3, (double)de.Position / de.Length, T("Copiando o disco", "Copying the disc")); }
			}
			File.Move(parte, DiscoNoJogo);
		}
		File.WriteAllText(Path.Combine(Jogo, "Breath of Fire IV.cue"), "FILE \"" + Imagem + "\" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\n");
	}

	void Extras() {
		string port = Path.Combine(Jogo, "port"), ini = Path.Combine(port, "bof4.ini");
		Directory.CreateDirectory(port);
		if (!File.Exists(ini) && File.Exists(Path.Combine(Base, "bof4.ini"))) File.Copy(Path.Combine(Base, "bof4.ini"), ini);
		foreach (string d in new[] { "hd", "personagens" }) {
			string de = Path.Combine(Base, d);
			if (!Directory.Exists(de)) continue;
			string[] fs = Directory.GetFiles(de, "*", SearchOption.AllDirectories);
			for (int i = 0; i < fs.Length; i++) {
				Continua();
				Diga(3, (double)i / fs.Length, T("Copiando as artes em HD", "Copying the HD art"));
				string alvo = Path.Combine(port, d, fs[i].Substring(de.Length + 1)), nome = Path.GetFileName(fs[i]);
				// As que a placa daqui ja fez ficam no lugar das antigas.
				if (d == "hd" && File.Exists(MarcaArtes) && (nome.StartsWith("mapas.") || nome.StartsWith("filme.") || nome.StartsWith("retratos."))) continue;
				var a = new FileInfo(fs[i]); var b = new FileInfo(alvo);
				if (b.Exists && b.Length == a.Length && b.LastWriteTimeUtc == a.LastWriteTimeUtc) continue;
				Directory.CreateDirectory(Path.GetDirectoryName(alvo));
				File.Copy(fs[i], alvo, true);
			}
		}
	}

	void Monta() {
		Diga(3, -1, T("Montando o jogo", "Building the game"));
		string bat = Path.Combine(Jogo, ".montar.bat");
		File.WriteAllText(bat, "@echo off\r\ncall \"%BOE_VC%\" >nul || exit /b 91\r\nset \"PATH=%BOE_ODIN%;%PATH%\"\r\ncd /d \"%BOE_JOGO%\"\r\ncall setup.bat\r\nexit /b %errorlevel%\r\n", Encoding.ASCII);
		var i = new ProcessStartInfo("cmd.exe", "/d /c .\\.montar.bat") { WorkingDirectory = Jogo, UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true };
		i.EnvironmentVariables["BOE_VC"] = VcVars();
		i.EnvironmentVariables["BOE_ODIN"] = Odin();
		i.EnvironmentVariables["BOE_JOGO"] = Jogo;
		string etapa = T("Lendo o disco", "Reading the disc");
		var ultimas = new Queue<string>();
		DataReceivedEventHandler linha = delegate(object o, DataReceivedEventArgs e) {
			if (e.Data == null) return;
			Anota(e.Data);
			lock (ultimas) { ultimas.Enqueue(e.Data); if (ultimas.Count > 200) ultimas.Dequeue(); }
			if (e.Data.Contains("written to disc")) etapa = T("Separando o código do jogo", "Extracting the game's code");
			else if (e.Data.Contains("function") || e.Data.Contains("overlay")) etapa = T("Compilando", "Compiling");
		};
		var t = Stopwatch.StartNew();
		using (var p = new Process { StartInfo = i }) {
			p.OutputDataReceived += linha; p.ErrorDataReceived += linha;
			p.Start(); rodando = p;
			p.BeginOutputReadLine(); p.BeginErrorReadLine();
			while (!p.WaitForExit(500)) Diga(3, -1, string.Format(T("{0} há {1}:{2:00}. Costuma levar de 5 a 20 minutos.", "{0} for {1}:{2:00}. It usually takes 5 to 20 minutes."), etapa, (int)t.Elapsed.TotalMinutes, t.Elapsed.Seconds));
			p.WaitForExit(); rodando = null;
			File.Delete(bat);
			Continua();
			if (p.ExitCode != 0) {
				string tudo; lock (ultimas) tudo = string.Join("\n", ultimas.ToArray()).ToLowerInvariant();
				if (tudo.Contains("out of memory") || tudo.Contains("bad allocation") || tudo.Contains("lnk1102")) throw new Aviso(T("Faltou memória para montar o jogo. Feche o navegador e outros programas e tente de novo.", "There was not enough memory to build the game. Close your browser and other programs and try again."));
				throw new Aviso(T("A montagem parou no meio. Clique em \"Ver registro\" e mande o arquivo instalacao.txt para a gente.", "The build stopped halfway. Click \"Open log\" and send us the file instalacao.txt."));
			}
		}
		string sdl = Path.Combine(Base, "SDL2.dll");
		if (File.Exists(sdl)) File.Copy(sdl, Path.Combine(Jogo, "port", "SDL2.dll"), true);
		File.Copy(Path.Combine(Base, "versao.txt"), Path.Combine(Jogo, Marca), true);
	}


	// ---- utilidades

	void Anota(string l) { lock (this) try { File.AppendAllText(Registro, l + "\r\n", Encoding.UTF8); } catch (IOException) { } }
	public void AnotaErro(Exception e) { Anota("ERRO: " + e); }

	void Extrai(string zip, string pasta, int passo, string texto) {
		using (var z = ZipFile.OpenRead(zip)) {
			string raiz = Path.GetFullPath(pasta) + Path.DirectorySeparatorChar;
			int k = 0;
			foreach (var e in z.Entries) {
				Continua();
				if (++k % 50 == 0) Diga(passo, (double)k / z.Entries.Count, texto);
				string alvo = Path.GetFullPath(Path.Combine(pasta, e.FullName.Replace('/', Path.DirectorySeparatorChar)));
				if (!alvo.StartsWith(raiz)) throw new Aviso(T("O arquivo baixado está danificado.", "The downloaded file is damaged."));
				if (e.FullName.EndsWith("/")) { Directory.CreateDirectory(alvo); continue; }
				Directory.CreateDirectory(Path.GetDirectoryName(alvo));
				using (var de = e.Open()) using (var para = File.Create(alvo)) de.CopyTo(para);
			}
		}
	}

	// Baixa para um .parte e continua de onde parou se a conexao cair.
	void Baixa(string url, string destino, int passo, string texto) {
		ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; // TLS 1.2
		string parte = destino + ".parte";
		if (File.Exists(parte)) File.Delete(parte);
		for (int vez = 1; ; vez++) {
			try {
				long tem = File.Exists(parte) ? new FileInfo(parte).Length : 0;
				var r = (HttpWebRequest)WebRequest.Create(url);
				r.UserAgent = "BreathOfEmbers"; r.Timeout = 30000; r.ReadWriteTimeout = 30000;
				if (tem > 0) r.AddRange(tem);
				using (var resp = (HttpWebResponse)r.GetResponse()) {
					bool segue = resp.StatusCode == HttpStatusCode.PartialContent;
					long total = resp.ContentLength < 0 ? -1 : resp.ContentLength + (segue ? tem : 0), feito = segue ? tem : 0;
					using (var de = resp.GetResponseStream()) using (var para = new FileStream(parte, segue ? FileMode.Append : FileMode.Create)) {
						byte[] b = new byte[1 << 16];
						for (int n; (n = de.Read(b, 0, b.Length)) > 0; ) {
							Continua(); para.Write(b, 0, n); feito += n;
							Diga(passo, total > 0 ? (double)feito / total : -1, total > 0 ? string.Format("{0}: {1} de {2} MB".Replace(" de ", T(" de ", " of ")), texto, feito >> 20, total >> 20) : texto);
						}
					}
					if (total > 0 && feito < total) throw new IOException("download curto");
				}
				if (File.Exists(destino)) File.Delete(destino);
				File.Move(parte, destino);
				return;
			} catch (OperationCanceledException) { throw; } catch (Exception e) {
				Anota("download " + vez + ": " + e.Message);
				if (vez == 4) throw new Aviso(T("Não consegui baixar. Confira a internet e tente de novo.", "The download failed. Check your connection and try again."));
				Thread.Sleep(1500 * vez);
			}
		}
	}
}

// A assinatura digital de um programa baixado, pelo proprio Windows.
static class Assinatura {
	[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
	struct Arquivo { public int Tam; public string Caminho; public IntPtr Mao, Tipo; }
	[StructLayout(LayoutKind.Sequential)]
	struct Dados { public int Tam; public IntPtr A, B; public int Tela, Revoga, Escolha; public IntPtr Arq; public int Acao; public IntPtr Estado, Url; public int Opcoes, Contexto; public IntPtr Extra; }
	[DllImport("wintrust.dll", CharSet = CharSet.Unicode)]
	static extern int WinVerifyTrust(IntPtr janela, [MarshalAs(UnmanagedType.LPStruct)] Guid acao, ref Dados d);

	public static bool Vale(string f) {
		var a = new Arquivo { Caminho = f }; a.Tam = Marshal.SizeOf(typeof(Arquivo));
		IntPtr p = Marshal.AllocHGlobal(a.Tam);
		try {
			Marshal.StructureToPtr(a, p, false);
			var d = new Dados { Tela = 2, Escolha = 1, Arq = p }; d.Tam = Marshal.SizeOf(typeof(Dados));
			if (WinVerifyTrust(new IntPtr(-1), new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE"), ref d) != 0) return false;
		} finally { Marshal.DestroyStructure(p, typeof(Arquivo)); Marshal.FreeHGlobal(p); }
		string dono = System.Security.Cryptography.X509Certificates.X509Certificate.CreateFromSignedFile(f).Subject;
		return dono.Contains("O=Microsoft Corporation");
	}
}

static class Idioma {
	public static bool Pt = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "pt";
	public static string T(string pt, string en) { return Pt ? pt : en; }
}
