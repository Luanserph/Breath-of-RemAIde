// A janela do launcher: quatro etapas, um botao grande e o andamento. Tudo e
// desenhado sobre a aquarela, em unidades de 1/96 de polegada vezes a escala.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Breath of Embers")]
[assembly: AssemblyProduct("Breath of Embers")]
[assembly: AssemblyVersion("1.0.0.0")]

class Janela : Form {
	const int L = 1000, A = 562, X = 48, LP = 452; // a janela, a margem e a coluna das etapas
	static readonly Color Tinta = Color.FromArgb(58, 40, 32), Fraca = Color.FromArgb(120, 98, 80), Verde = Color.FromArgb(74, 122, 58), Brasa = Color.FromArgb(196, 72, 44);

	class Botao { public RectangleF R; public string Texto; public Action Faz; public bool Grande; }

	readonly Motor motor;
	readonly float s;
	readonly Image fundo;
	readonly Font titulo, corpo, forte, miudo, grande;
	readonly PrivateFontCollection fontes = new PrivateFontCollection();
	readonly List<Botao> botoes = new List<Botao>();
	int foco = -1, sobre = -1, passo = -1;
	double fracao; string texto = "", erro = "";
	bool ocupado, temOdin, temVs;
	readonly System.Windows.Forms.Timer relogio = new System.Windows.Forms.Timer { Interval = 40 };
	float onda;

	static string T(string pt, string en) { return Idioma.T(pt, en); }

	public Janela(Motor m) {
		motor = m;
		using (var g = Graphics.FromHwnd(IntPtr.Zero)) s = Math.Max(1f, Math.Min(g.DpiX / 96f, Screen.PrimaryScreen.WorkingArea.Width / (L + 40f)));
		AutoScaleMode = AutoScaleMode.None;
		Text = "Breath of Embers";
		FormBorderStyle = FormBorderStyle.FixedSingle;
		MaximizeBox = false;
		StartPosition = FormStartPosition.CenterScreen;
		ClientSize = new Size((int)(L * s), (int)(A * s));
		DoubleBuffered = true;
		KeyPreview = true;
		fundo = Image.FromStream(Recurso("fundo.jpg"));
		Icon = new Icon(Recurso("icone.ico"));
		foreach (string f in new[] { "overlock-latin-400-normal.ttf", "overlock-latin-700-normal.ttf", "overlock-latin-900-normal.ttf" }) Fonte(f);
		titulo = Letra(40, FontStyle.Bold); grande = Letra(20, FontStyle.Bold); forte = Letra(16, FontStyle.Bold); corpo = Letra(15.5f, FontStyle.Regular); miudo = Letra(14, FontStyle.Regular);
		motor.Diga = delegate(int p, double f, string t) { passo = p; fracao = f; texto = t; };
		relogio.Tick += delegate { onda += 0.012f; if (onda > 1.3f) onda = -0.3f; Invalidate(); };
		motor.ProcuraDisco();
		Confere();
	}

	static Stream Recurso(string n) { return Assembly.GetExecutingAssembly().GetManifestResourceStream(n); }

	void Fonte(string n) {
		using (var r = Recurso(n)) {
			byte[] b = new byte[r.Length]; r.Read(b, 0, b.Length);
			IntPtr p = Marshal.AllocCoTaskMem(b.Length); // fica: a colecao usa a memoria
			Marshal.Copy(b, 0, p, b.Length);
			fontes.AddMemoryFont(p, b.Length);
		}
	}

	Font Letra(float px, FontStyle e) {
#if TESTE
		return new Font("Overlock", px * s, e, GraphicsUnit.Pixel);
#else
		try {
			foreach (var f in fontes.Families) if (f.Name == "Overlock" && f.IsStyleAvailable(e)) return new Font(f, px * s, e, GraphicsUnit.Pixel);
		} catch (ArgumentException) { }
		return new Font("Segoe UI", px * s * 0.94f, e, GraphicsUnit.Pixel);
#endif
	}

	// ---- estado

	string Nova { get { return motor.VersaoNova; } }
	string Velha { get { return motor.VersaoInstalada; } }
	bool Pronto { get { return Velha != "" && Velha == Nova; } }

	void Confere() {
		temOdin = motor.TemOdin; temVs = motor.TemCompilador;
		botoes.Clear();
		string principal; Action faz;
		if (ocupado) { principal = T("Parar", "Stop"); faz = Para; }
		else if (Pronto) { principal = T("Jogar", "Play"); faz = Joga; }
		else if (!motor.TemDisco) { principal = T("Escolher o disco", "Choose the disc"); faz = Escolhe; }
		else if (Velha != "") { principal = T("Atualizar para a ", "Update to ") + Nova; faz = Instala; }
		else { principal = T("Instalar", "Install"); faz = Instala; }
		botoes.Add(new Botao { R = new RectangleF(X, 452, 250, 54), Texto = principal, Faz = faz, Grande = true });
		float x = X;
		Action<string, Action> elo = delegate(string t, Action a) { float w = Mede(t, miudo); botoes.Add(new Botao { R = new RectangleF(x, 520, w, 22), Texto = t, Faz = a }); x += w + 22; };
		if (!ocupado) {
			if (Velha != "" && !Pronto) elo(T("Jogar a ", "Play ") + Velha, Joga);
			if (Velha == "" && motor.Disco != null) elo(T("Trocar o disco", "Change the disc"), Escolhe);
		}
		if (File.Exists(motor.Registro)) elo(T("Ver registro", "Open log"), delegate { Abre(motor.Registro); });
		elo(T("Abrir a pasta", "Open the folder"), delegate { Abre(motor.Base); });
		elo(T("English", "Português"), delegate { Idioma.Pt = !Idioma.Pt; Confere(); });
		foco = Math.Min(foco, botoes.Count - 1);
		Invalidate();
	}

	float Mede(string t, Font f) { using (var g = CreateGraphics()) return g.MeasureString(t, f, 9999, StringFormat.GenericTypographic).Width / s + 2; }

	static void Abre(string f) { try { Process.Start(new ProcessStartInfo(f) { UseShellExecute = true }); } catch (Exception) { } }

	void Escolhe() {
		using (var d = new OpenFileDialog { Title = T("Escolha o disco do Breath of Fire IV (.bin ou .cue)", "Choose the Breath of Fire IV disc (.bin or .cue)"), Filter = T("Imagem do disco", "Disc image") + " (*.bin;*.cue;*.img)|*.bin;*.cue;*.img|" + T("Todos os arquivos", "All files") + "|*.*" }) {
			if (d.ShowDialog(this) != DialogResult.OK) return;
			erro = "";
			try { motor.Disco = Motor.Confere(d.FileName); } catch (Aviso e) { erro = e.Message; } catch (IOException) { erro = T("Não consegui ler esse arquivo.", "That file could not be read."); } catch (UnauthorizedAccessException) { erro = T("Não consegui ler esse arquivo.", "That file could not be read."); }
		}
		Confere();
	}

	void Joga() {
		try { motor.Joga(); Close(); } catch (Exception e) { motor.AnotaErro(e); erro = T("O jogo não abriu. Clique em \"Ver registro\".", "The game did not open. Click \"Open log\"."); Confere(); }
	}

	void Para() { texto = T("Parando...", "Stopping..."); new Thread(motor.Pare) { IsBackground = true }.Start(); }

	void Instala() {
		erro = ""; ocupado = true; passo = -1; fracao = -1; texto = T("Começando", "Starting");
		Confere(); relogio.Start();
		new Thread(delegate() {
			string falha = "";
			try { motor.Instala(); }
			catch (OperationCanceledException) { falha = T("Instalação parada. Ela continua de onde estava quando você quiser.", "Installation stopped. It picks up where it was whenever you want."); }
			catch (Aviso e) { falha = e.Message; motor.AnotaErro(e); }
			catch (Exception e) { motor.AnotaErro(e); falha = T("Algo inesperado aconteceu: ", "Something unexpected happened: ") + e.Message; }
			BeginInvoke((Action)delegate { ocupado = false; passo = -1; erro = falha; relogio.Stop(); Confere(); if (falha == "") System.Media.SystemSounds.Asterisk.Play(); });
		}) { IsBackground = true }.Start();
	}

	protected override void OnFormClosing(FormClosingEventArgs e) {
		if (ocupado) {
			if (MessageBox.Show(this, T("A instalação ainda não terminou. Fechar mesmo assim?", "The installation has not finished. Close anyway?"), Text, MessageBoxButtons.YesNo) != DialogResult.Yes) e.Cancel = true;
			else motor.Pare();
		}
		base.OnFormClosing(e);
	}

	// ---- mouse e teclado

	int Qual(Point p) { for (int i = 0; i < botoes.Count; i++) if (botoes[i].R.Contains(p.X / s, p.Y / s)) return i; return -1; }
	protected override void OnMouseMove(MouseEventArgs e) { int q = Qual(e.Location); if (q != sobre) { sobre = q; Cursor = q >= 0 ? Cursors.Hand : Cursors.Default; Invalidate(); } }
	protected override void OnMouseClick(MouseEventArgs e) { int q = Qual(e.Location); if (q >= 0 && e.Button == MouseButtons.Left) botoes[q].Faz(); }
	protected override bool ProcessCmdKey(ref Message m, Keys k) {
		if (k == Keys.Tab || k == (Keys.Tab | Keys.Shift)) { int n = botoes.Count; foco = foco < 0 ? 0 : (foco + (k == Keys.Tab ? 1 : n - 1)) % n; Invalidate(); return true; }
		if (k == Keys.Enter || k == Keys.Space) { if (!ocupado || foco >= 0) botoes[Math.Max(foco, 0)].Faz(); return true; }
		return base.ProcessCmdKey(ref m, k);
	}

	// ---- desenho

	static GraphicsPath Redondo(RectangleF r, float c) {
		var p = new GraphicsPath(); c *= 2;
		p.AddArc(r.X, r.Y, c, c, 180, 90); p.AddArc(r.Right - c, r.Y, c, c, 270, 90); p.AddArc(r.Right - c, r.Bottom - c, c, c, 0, 90); p.AddArc(r.X, r.Bottom - c, c, c, 90, 90);
		p.CloseFigure(); return p;
	}

	RectangleF E(float x, float y, float w, float h) { return new RectangleF(x * s, y * s, w * s, h * s); }
	void Escreve(Graphics g, string t, Font f, Color c, float x, float y, float w = 900, float h = 0) {
		using (var b = new SolidBrush(c)) g.DrawString(t, f, b, h > 0 ? E(x, y, w, h) : E(x, y, w, 200), StringFormat.GenericTypographic);
	}

	protected override void OnPaint(PaintEventArgs e) {
		var g = e.Graphics;
		g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.InterpolationMode = InterpolationMode.HighQualityBicubic;
		g.DrawImage(fundo, new Rectangle(0, 0, ClientSize.Width, ClientSize.Height));
		using (var b = new LinearGradientBrush(E(0, 0, 640, A), Color.FromArgb(205, 253, 249, 238), Color.FromArgb(0, 253, 249, 238), 0f)) g.FillRectangle(b, E(0, 0, 639, A));
		Escreve(g, "Breath of Embers", titulo, Tinta, X, 30);
		Escreve(g, T("Um remake HD-2D de fã de Breath of Fire IV. Versão ", "A fan HD-2D remake of Breath of Fire IV. Version ") + Nova, corpo, Fraca, X + 2, 82);

		bool disco = motor.TemDisco;
		Etapa(g, 0, 120, disco, T("O seu disco", "Your disc"), disco ? (motor.Disco != null ? Path.GetFileName(motor.Disco) : T("Já está na pasta do jogo.", "Already in the game's folder.")) : T("Breath of Fire IV de PS1, versão americana, em .bin. O arquivo é só lido.", "Breath of Fire IV for PS1, US release, as .bin. The file is only read."));
		Etapa(g, 1, 190, temOdin || Pronto, "Odin", temOdin || Pronto ? T("Pronto.", "Ready.") : T("A linguagem em que o remake é escrito. Baixa 143 MB.", "The language the remake is written in. Downloads 143 MB."));
		Etapa(g, 2, 260, temVs || Pronto, T("Compilador da Microsoft", "Microsoft's compiler"), temVs || Pronto ? T("Pronto.", "Ready.") : T("Gratuito, uma vez só. Baixa uns 2 GB, e o Windows pede a sua permissão.", "Free, once only. Downloads about 2 GB, and Windows asks for your permission."));
		Etapa(g, 3, 330, Pronto, T("Montar o jogo", "Build the game"), Pronto ? T("Tudo certo. É só jogar.", "All set. Just play.") : Velha != "" ? T("Instalada: ", "Installed: ") + Velha + T(". Seus saves e ajustes ficam como estão.", ". Your saves and settings stay as they are.") : T("Feito no seu PC, a partir do seu disco. De 5 a 20 minutos.", "Made on your PC, from your disc. 5 to 20 minutes."));

		if (ocupado) {
			using (var p = Redondo(E(X, 405, LP, 10), 5 * s)) using (var b = new SolidBrush(Color.FromArgb(120, 58, 40, 32))) g.FillPath(b, p);
			float a = fracao >= 0 ? 0 : Math.Max(0, onda), z = fracao >= 0 ? (float)Math.Min(1, fracao) : Math.Min(1, onda + 0.3f);
			if ((z - a) * LP > 10) using (var p = Redondo(E(X + a * LP, 405, (z - a) * LP, 10), 5 * s)) using (var b = new SolidBrush(Brasa)) g.FillPath(b, p);
			Escreve(g, texto, miudo, Tinta, X, 421, 560, 34);
		} else if (erro != "") {
			using (var p = Redondo(E(X - 10, 398, 560, 48), 8 * s)) using (var b = new SolidBrush(Color.FromArgb(235, 255, 243, 232))) g.FillPath(b, p);
			using (var b = new SolidBrush(Brasa)) g.FillRectangle(b, E(X - 10, 404, 4, 36));
			Escreve(g, erro, miudo, Tinta, X + 4, 403, 536, 42);
		}
		for (int i = 0; i < botoes.Count; i++) Pinta(g, botoes[i], i == sobre, i == foco);
	}

	void Etapa(Graphics g, int n, float y, bool feito, string nome, string linha) {
		bool agora = ocupado && passo == n;
		var c = E(X, y + 4, 30, 30);
		using (var b = new SolidBrush(feito ? Verde : agora ? Brasa : Color.FromArgb(150, 255, 252, 244))) g.FillEllipse(b, c);
		if (!feito && !agora) using (var p = new Pen(Fraca, 1.6f * s)) g.DrawEllipse(p, c);
		if (feito) using (var p = new Pen(Color.White, 3 * s) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
			g.DrawLines(p, new[] { new PointF((X + 8.5f) * s, (y + 19.5f) * s), new PointF((X + 13.5f) * s, (y + 24.5f) * s), new PointF((X + 22) * s, (y + 14) * s) });
		else using (var f = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) using (var b = new SolidBrush(agora ? Color.White : Fraca)) g.DrawString((n + 1).ToString(), forte, b, new RectangleF(c.X, c.Y + s, c.Width, c.Height), f);
		Escreve(g, nome, forte, Tinta, X + 44, y);
		Escreve(g, linha, miudo, feito ? Fraca : Tinta, X + 44, y + 22, LP - 20, 38);
	}

	void Pinta(Graphics g, Botao b, bool sobre, bool foco) {
		var r = E(b.R.X, b.R.Y, b.R.Width, b.R.Height);
		if (!b.Grande) {
			Escreve(g, b.Texto, miudo, Tinta, b.R.X, b.R.Y + 2, b.R.Width + 20);
			using (var p = new Pen(sobre || foco ? Brasa : Color.FromArgb(150, Fraca), (foco ? 2 : 1) * s)) g.DrawLine(p, r.X, r.Bottom - 2 * s, r.Right, r.Bottom - 2 * s);
			return;
		}
		Color cor = ocupado ? Color.FromArgb(110, 88, 76) : Brasa;
		if (sobre) cor = ControlPaint.Light(cor, 0.25f);
		using (var p = Redondo(E(b.R.X, b.R.Y + 3, b.R.Width, b.R.Height), 12 * s)) using (var q = new SolidBrush(Color.FromArgb(70, 58, 40, 32))) g.FillPath(q, p);
		using (var p = Redondo(r, 12 * s)) {
			using (var q = new SolidBrush(cor)) g.FillPath(q, p);
			using (var q = new Pen(foco ? Tinta : Color.FromArgb(90, 255, 255, 255), (foco ? 2.5f : 1.5f) * s)) g.DrawPath(q, p);
		}
		using (var f = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) g.DrawString(b.Texto, grande, Brushes.White, r, f);
	}

	[DllImport("user32.dll")] static extern bool SetProcessDPIAware();

	[STAThread]
	static int Main(string[] a) {
		string pasta = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
#if TESTE
		if (a.Length > 1) pasta = Path.GetFullPath(a[1]);
		if (a.Length > 2) Idioma.Pt = a[2] == "pt";
#endif
		try { SetProcessDPIAware(); } catch (Exception) { }
		bool so;
		using (new Mutex(true, "BreathOfEmbersLauncher", out so)) {
#if !TESTE
			if (!so) return 0;
#endif
			Application.EnableVisualStyles();
			Application.SetCompatibleTextRenderingDefault(false);
			var j = new Janela(new Motor(pasta));
#if TESTE
			if (a.Length > 3 && a[3] == "ocupado") { j.motor.Disco = "Breath of Fire IV.bin"; j.temOdin = true; j.ocupado = true; j.temVs = true; j.passo = 3; j.fracao = -1; j.onda = .35f; j.texto = T("Compilando há 3:12. Costuma levar de 5 a 20 minutos.", "Compiling for 3:12. It usually takes 5 to 20 minutes."); j.Confere(); j.temOdin = j.temVs = true; }
			if (a.Length > 3 && a[3] == "erro") { j.motor.Disco = "Breath of Fire IV.bin"; File.WriteAllText(j.motor.Registro, ""); j.erro = T("Faltou memória para montar o jogo. Feche o navegador e outros programas e tente de novo.", ""); j.Confere(); }
#endif
			Application.Run(j);
		}
		return 0;
	}
}
