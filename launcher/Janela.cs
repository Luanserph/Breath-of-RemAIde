// A janela do launcher: o mesmo menu da tela de titulo do jogo, com a
// preparacao e as opcoes num painel ao lado. Tudo e desenhado aqui, em unidades
// de 1/96 de polegada vezes a escala.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Breath of Embers")]
[assembly: AssemblyProduct("Breath of Embers")]
[assembly: AssemblyVersion("1.1.0.0")]

class Janela : Form {
	const int L = 1100, A = 619, X = 62, Y0 = 236, LINHA = 47; // a janela, a margem, o menu
	const int PX = 556, PY = 34, PL = 512, PA = 551; // o painel
	static readonly Color Tinta = Color.FromArgb(19, 9, 14), Papel = Color.FromArgb(242, 227, 199), Fraca = Color.FromArgb(188, 166, 142), Ouro = Color.FromArgb(237, 161, 61), Escuro = Color.FromArgb(43, 18, 13), Verde = Color.FromArgb(126, 178, 92), Brasa = Color.FromArgb(222, 96, 58);

	enum Painel { Nenhum, Preparo, Opcoes }
	// Um lugar que se clica: uma linha do menu, uma pilula, um elo ou o valor de uma opcao.
	class Lugar { public RectangleF R; public string Texto; public Action Faz; public Action Volta; public int Linha = -1; public bool Aceso, Pilula; public Ajuste Ajuste; }

	readonly Motor motor;
	readonly float s;
	readonly Bitmap fundo;
	readonly Image logo, heroi;
	readonly Font titulo, menu, forte, corpo, miudo;
	readonly PrivateFontCollection fontes = new PrivateFontCollection();
	readonly List<Lugar> lugares = new List<Lugar>();
	readonly Stopwatch tempo = Stopwatch.StartNew();
	readonly System.Windows.Forms.Timer relogio = new System.Windows.Forms.Timer { Interval = 33 };
	Painel painel = Painel.Nenhum;
	int escolha, linhas, sobre = -1, passo = -1;
	float faixa, onda = -.3f, forca;
	double fracao, antes; string texto = "", erro = "";
	bool ocupado, temOdin, temVs, original, temArtes, artesNoMeio;
	double sai = -1;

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
		logo = Image.FromStream(Recurso("logo.png")); heroi = Image.FromStream(Recurso("foulu.png"));
		fundo = Fundo();
		Icon = new Icon(Recurso("icone.ico"));
		foreach (string f in new[] { "overlock-latin-400-normal.ttf", "overlock-latin-700-normal.ttf", "overlock-latin-900-normal.ttf" }) Fonte(f);
		titulo = Letra(27, FontStyle.Bold); menu = Letra(31, FontStyle.Bold); forte = Letra(17, FontStyle.Bold); corpo = Letra(16, FontStyle.Regular); miudo = Letra(14.5f, FontStyle.Regular);
		original = motor.Original;
		motor.Diga = delegate(int p, double f, string t) { passo = p; fracao = f; texto = t; };
		relogio.Tick += delegate { Anda(); };
		motor.ProcuraDisco();
		if (!Pronto) painel = Painel.Preparo;
		Confere();
		relogio.Start();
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

	// A arte com o escuro onde vao as letras, feita uma vez no tamanho da janela.
	Bitmap Fundo() {
		int w = (int)(L * s), h = (int)(A * s);
		var b = new Bitmap(w, h, PixelFormat.Format32bppPArgb);
		using (var arte = Image.FromStream(Recurso("fundo.jpg"))) using (var g = Graphics.FromImage(b)) {
			g.InterpolationMode = InterpolationMode.HighQualityBicubic;
			g.DrawImage(arte, new Rectangle(0, 0, w, h));
			Sombra(g, new RectangleF(0, 0, w * .50f, h), 246, 0, 0f);
			Sombra(g, new RectangleF(0, h * .66f, w, h * .34f), 0, 205, 90f);
			g.DrawImage(logo, 30 * s, 26 * s, 330 * s, 330 * s * logo.Height / logo.Width);
		}
		return b;
	}

	static void Sombra(Graphics g, RectangleF r, int a, int z, float angulo) {
		using (var p = new LinearGradientBrush(new RectangleF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color.Black, Color.Black, angulo)) {
			var c = new ColorBlend(9);
			for (int i = 0; i < 9; i++) { float k = i / 8f, e = k * k * (3 - 2 * k); c.Positions[i] = k; c.Colors[i] = Color.FromArgb((int)(a + (z - a) * e), Tinta); }
			p.InterpolationColors = c;
			g.FillRectangle(p, r);
		}
	}

	// ---- estado

	string Nova { get { return motor.VersaoNova; } }
	string Velha { get { return motor.VersaoInstalada; } }
	bool Pronto { get { return Velha != "" && Velha == Nova; } }

	void Linha(string t, Action a) { lugares.Add(new Lugar { R = new RectangleF(X - 24, Y0 + linhas * LINHA, 330, LINHA), Texto = t, Faz = a, Linha = linhas }); linhas++; }

	void Confere() {
		temOdin = motor.TemOdin; temVs = motor.TemCompilador; temArtes = motor.TemArtes; artesNoMeio = motor.ArtesNoMeio;
		lugares.Clear(); linhas = 0;
		Action preparo = delegate { painel = painel == Painel.Preparo ? Painel.Nenhum : Painel.Preparo; Confere(); };
		if (ocupado) {
			Linha(T("Parar", "Stop"), Para);
			Linha(T("Preparação", "Setup"), delegate { painel = Painel.Preparo; Confere(); });
		} else {
			if (Pronto) Linha(T("Jogar", "Play"), Joga);
			else if (Velha != "") { Linha(T("Atualizar", "Update"), Instala); Linha(T("Jogar a ", "Play ") + Velha, Joga); }
			else if (!motor.TemDisco) Linha(T("Escolher o disco", "Choose the disc"), Escolhe);
			else Linha(T("Preparar o jogo", "Set up the game"), Instala);
			if (Pronto && !temArtes) Linha(artesNoMeio ? T("Continuar as artes HD", "Resume the HD art") : T("Fazer as artes em HD", "Make the HD art"), FazArtes);
			Linha(T("Preparação", "Setup"), preparo);
			if (motor.TemAjustes) Linha(T("Opções", "Options"), delegate { painel = painel == Painel.Opcoes ? Painel.Nenhum : Painel.Opcoes; Confere(); });
		}
		Linha(T("Abrir a pasta", "Open the folder"), delegate { Abre(motor.Base); });
		Linha(T("Sair", "Quit"), Close);
		escolha = Math.Max(0, Math.Min(escolha, linhas - 1));

		// As pilulas do canto.
		float y = A - 54;
		float x = Pilula(X - 24, y, "Português", Idioma.Pt, delegate { Idioma.Pt = true; Confere(); });
		x = Pilula(x, y, "English", !Idioma.Pt, delegate { Idioma.Pt = false; Confere(); });
		if (Velha != "" && !ocupado) {
			x += 14;
			x = Pilula(x, y, "Remaster", !original, delegate { motor.Original = original = false; Confere(); });
			Pilula(x, y, "Original", original, delegate { motor.Original = original = true; Confere(); });
		}

		if (painel == Painel.Preparo) {
			float ex = PX + 28;
			Action<string, Action> elo = delegate(string t, Action a) { float w = Mede(t, miudo); lugares.Add(new Lugar { R = new RectangleF(ex, PY + PA - 44, w, 24), Texto = t, Faz = a }); ex += w + 24; };
			if (!ocupado && Velha == "" && motor.Disco != null) elo(T("Trocar o disco", "Change the disc"), Escolhe);
			if (File.Exists(motor.Registro)) elo(T("Ver registro", "Open log"), delegate { Abre(motor.Registro); });
		} else if (painel == Painel.Opcoes) {
			float oy = PY + 82;
			foreach (var a in motor.Ajustes()) {
				var q = a;
				lugares.Add(new Lugar { R = new RectangleF(PX + 18, oy, PL - 36, 42), Ajuste = q, Faz = delegate { q.Passo(1); motor.Guarda(q); Confere(); }, Volta = delegate { q.Passo(-1); motor.Guarda(q); Confere(); } });
				oy += 46;
			}
		}
		Invalidate();
	}

	float Pilula(float x, float y, string t, bool aceso, Action a) {
		float w = Mede(t, corpo) + 26;
		lugares.Add(new Lugar { R = new RectangleF(x, y, w, 30), Texto = t, Faz = a, Aceso = aceso, Pilula = true });
		return x + w + 4;
	}

	float Mede(string t, Font f) { using (var g = CreateGraphics()) return g.MeasureString(t, f, 9999, StringFormat.GenericTypographic).Width / s + 2; }

	static void Abre(string f) { try { Process.Start(new ProcessStartInfo(f) { UseShellExecute = true }); } catch (Exception) { } }

	void Escolhe() {
		using (var d = new OpenFileDialog { Title = T("Escolha o disco do Breath of Fire IV (.bin ou .cue)", "Choose the Breath of Fire IV disc (.bin or .cue)"), Filter = T("Imagem do disco", "Disc image") + " (*.bin;*.cue;*.img)|*.bin;*.cue;*.img|" + T("Todos os arquivos", "All files") + "|*.*" }) {
			if (d.ShowDialog(this) != DialogResult.OK) return;
			erro = ""; painel = Painel.Preparo;
			try { motor.Disco = Motor.Confere(d.FileName); } catch (Aviso e) { erro = e.Message; } catch (IOException) { erro = T("Não consegui ler esse arquivo.", "That file could not be read."); } catch (UnauthorizedAccessException) { erro = T("Não consegui ler esse arquivo.", "That file could not be read."); }
		}
		Confere();
	}

	void Joga() {
		if (sai >= 0) return;
		try { motor.Joga(); } catch (Exception e) { motor.AnotaErro(e); erro = T("O jogo não abriu. Clique em \"Ver registro\".", "The game did not open. Click \"Open log\"."); painel = Painel.Preparo; Confere(); return; }
		// A forca que ele juntou se solta e ele vai embora, como quando vence uma luta.
		sai = tempo.Elapsed.TotalSeconds;
	}

	void Para() { texto = T("Parando...", "Stopping..."); new Thread(motor.Pare) { IsBackground = true }.Start(); }

	void Instala() { Trabalha(motor.Instala); }
	void FazArtes() { Trabalha(motor.FazArtes); }

	void Trabalha(Action oque) {
		erro = ""; ocupado = true; passo = -1; fracao = -1; texto = T("Começando", "Starting"); painel = Painel.Preparo;
		Confere();
		new Thread(delegate() {
			string falha = "";
			try { oque(); }
			catch (OperationCanceledException) { falha = T("Instalação parada. Ela continua de onde estava quando você quiser.", "Installation stopped. It picks up where it was whenever you want."); }
			catch (Aviso e) { falha = e.Message; motor.AnotaErro(e); }
			catch (Exception e) { motor.AnotaErro(e); falha = T("Algo inesperado aconteceu: ", "Something unexpected happened: ") + e.Message; }
			BeginInvoke((Action)delegate { ocupado = false; passo = -1; erro = falha; escolha = 0; Confere(); if (falha == "") System.Media.SystemSounds.Asterisk.Play(); });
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

	int Qual(Point p) { for (int i = 0; i < lugares.Count; i++) if (lugares[i].R.Contains(p.X / s, p.Y / s)) return i; return -1; }
	protected override void OnMouseMove(MouseEventArgs e) {
		int q = Qual(e.Location);
		if (q == sobre) return;
		sobre = q; Cursor = q >= 0 ? Cursors.Hand : Cursors.Default;
		if (q >= 0 && lugares[q].Linha >= 0) escolha = lugares[q].Linha;
	}
	protected override void OnMouseClick(MouseEventArgs e) {
		int q = Qual(e.Location); if (q < 0 || sai >= 0) return;
		if (e.Button == MouseButtons.Right && lugares[q].Volta != null) lugares[q].Volta();
		else if (e.Button == MouseButtons.Left) { if (lugares[q].Volta != null && e.X / s < PX + PL * .72f && e.X / s > PX + PL * .5f) lugares[q].Volta(); else lugares[q].Faz(); }
	}
	protected override bool ProcessCmdKey(ref Message m, Keys k) {
		if (sai >= 0) return true;
		if (k == Keys.Up || k == Keys.Down) { escolha = (escolha + (k == Keys.Down ? 1 : linhas - 1)) % linhas; return true; }
		if (k == Keys.Enter || k == Keys.Space) { foreach (var l in lugares) if (l.Linha == escolha) { l.Faz(); break; } return true; }
		if (k == Keys.Escape && painel != Painel.Nenhum && !ocupado) { painel = Painel.Nenhum; Confere(); return true; }
		return base.ProcessCmdKey(ref m, k);
	}

	// ---- o Fou-Lu: juntando forca no Jogar e enquanto prepara, de joelhos longe dele

	const float HX = 452, HY = A - 32, VIRA = .75f, SAIDA = 2.3f; // onde ele pisa; quando comeca a andar, quando a janela fecha

	static readonly int[][] Sobe = { new[] { 6, 5, 4, 2, 1, 23 }, new[] { 23, 11 } };
	static readonly int[][] Desce = { new[] { 1, 2, 3, 4, 5, 6 }, new[] { 23 } };
	static readonly int[][] Fica = { new[] { 7 }, new[] { 23 }, new[] { 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 } };
	static readonly int[] Vence = { 48, 49, 51, 52, 58, 59, 60, 61, 62, 63, 64 }, Anda_ = { 65, 66, 67, 68 };
	int pose = 2, quadro = 11, naFila; int[] fila; double quando;

	int Quer() { return ocupado ? 2 : Math.Max(0, 2 - escolha); }
	void Vai(float t, float dt) {
		quadro = t < VIRA ? Vence[(int)(t / VIRA * Vence.Length)] : Anda_[(int)((t - VIRA) / .13f) % Anda_.Length];
		forca *= (float)Math.Exp(-9 * dt);
	}

	void Anda() {
		double agora = tempo.Elapsed.TotalSeconds;
		float dt = (float)Math.Min(agora - antes, .1); antes = agora;
		if (sai >= 0) { Vai((float)(agora - sai), dt); if (agora - sai > SAIDA) { relogio.Stop(); Close(); return; } Invalidate(); return; }
		faixa += (escolha - faixa) * (1 - (float)Math.Exp(-18 * dt));
		float alvo = ocupado ? (fracao >= 0 ? .5f + (float)fracao * .7f : .8f) : pose == 2 ? 1 : pose == 1 ? .25f : 0;
		forca += (alvo - forca) * (1 - (float)Math.Exp(-4 * dt));
		onda += dt * .45f; if (onda > 1.3f) onda = -.3f;
		if (fila != null) {
			if (agora - quando > .075) { quando = agora; if (++naFila >= fila.Length) fila = null; else quadro = fila[naFila]; }
		} else if (Quer() != pose) {
			bool mais = Quer() > pose; fila = mais ? Sobe[pose] : Desce[pose - 1]; pose += mais ? 1 : -1; naFila = 0; quadro = fila[0]; quando = agora;
		} else { var f = Fica[pose]; quadro = f[(int)((agora - quando) / .09) % f.Length]; }
		Invalidate();
	}

	static float Sorte(int n) { unchecked { uint h = (uint)n * 374761393u + 668265263u; h = (h ^ (h >> 13)) * 1274126177u; return ((h ^ (h >> 16)) & 0xffffff) / 16777216f; } }

	void Brilho(Graphics g, float x, float y, float r, Color c, float a) {
		if (a <= .01f || r <= .5f) return;
		var q = new RectangleF((x - r) * s, (y - r) * s, 2 * r * s, 2 * r * s);
		using (var p = new GraphicsPath()) {
			p.AddEllipse(q);
			using (var b = new PathGradientBrush(p)) {
				b.CenterColor = Color.FromArgb((int)(Math.Min(a, 1) * 255), c); b.SurroundColors = new[] { Color.FromArgb(0, c) };
				b.Blend = new Blend(5) { Positions = new[] { 0f, .3f, .55f, .8f, 1f }, Factors = new[] { 0f, .12f, .36f, .72f, 1f } };
				g.FillEllipse(b, q);
			}
		}
	}

	void Heroi(Graphics g, float x, float y) {
		float t = (float)tempo.Elapsed.TotalSeconds, meio = y - 82;
		if (forca > .02f) {
			float pulsa = .85f + .15f * (float)Math.Sin(t * 9);
			Brilho(g, x, meio, 120 + 40 * forca, Color.FromArgb(132, 98, 255), .55f * forca * pulsa);
			for (int i = 0; i < 18; i++) {
				float em = t * (.7f + .6f * Sorte(i * 5)) + Sorte(i * 5 + 1), k = em - (float)Math.Floor(em); int n = i * 71 + (int)em * 353;
				float volta = Sorte(n) * 6.283f, longe = (1 - k) * (1 - k) * (110 + 110 * Sorte(n + 1));
				Brilho(g, x + (float)Math.Cos(volta) * longe, meio + (float)Math.Sin(volta) * longe * .8f, 2.5f + 3.5f * k, Color.FromArgb(220, 205, 255), (float)Math.Sin(k * Math.PI) * forca);
			}
		}
		float e = (float)Math.Max(2, Math.Round(2.8 * s)); // pontos inteiros: ele continua nitido
		var im = g.InterpolationMode; var po = g.PixelOffsetMode;
		g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
		float px = (float)Math.Round(x * s), py = (float)Math.Round(y * s);
		// Virado para a direita, com os pes em x, y.
		var para = new[] { new PointF(px + 78 * e, py - 101 * e), new PointF(px - 66 * e, py - 101 * e), new PointF(px + 78 * e, py + 27 * e) };
		g.DrawImage(heroi, para, new RectangleF(quadro % 12 * 144, quadro / 12 * 128, 144, 128), GraphicsUnit.Pixel);
		g.InterpolationMode = im; g.PixelOffsetMode = po;
	}

	// ---- desenho

	static GraphicsPath Redondo(RectangleF r, float c) {
		var p = new GraphicsPath(); c = Math.Min(c * 2, Math.Min(r.Width, r.Height));
		p.AddArc(r.X, r.Y, c, c, 180, 90); p.AddArc(r.Right - c, r.Y, c, c, 270, 90); p.AddArc(r.Right - c, r.Bottom - c, c, c, 0, 90); p.AddArc(r.X, r.Bottom - c, c, c, 90, 90);
		p.CloseFigure(); return p;
	}

	RectangleF E(float x, float y, float w, float h) { return new RectangleF(x * s, y * s, w * s, h * s); }
	void Cheio(Graphics g, RectangleF r, float c, Color cor) { using (var p = Redondo(r, c * s)) using (var b = new SolidBrush(cor)) g.FillPath(b, p); }
	void Escreve(Graphics g, string t, Font f, Color c, float x, float y, float w = 900, float h = 200, bool sombra = false) {
		if (sombra) using (var b = new SolidBrush(Color.FromArgb(170, 12, 5, 8))) g.DrawString(t, f, b, E(x + 1.6f, y + 1.8f, w, h), StringFormat.GenericTypographic);
		using (var b = new SolidBrush(c)) g.DrawString(t, f, b, E(x, y, w, h), StringFormat.GenericTypographic);
	}
	void Centro(Graphics g, string t, Font f, Color c, RectangleF r) {
		using (var m = new StringFormat(StringFormat.GenericTypographic) { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) using (var b = new SolidBrush(c)) g.DrawString(t, f, b, r, m);
	}

	protected override void OnPaintBackground(PaintEventArgs e) { }
	protected override void OnPaint(PaintEventArgs e) {
		var g = e.Graphics;
		Desenha(g, sai < 0);
		if (sai < 0) return;
		float t = (float)(tempo.Elapsed.TotalSeconds - sai);
		Escurece(g, .9f * Suave((t - .25f) / .9f));
		Heroi(g, HX - 46 * Math.Max(0, t - VIRA), HY + 9 * Math.Max(0, t - VIRA));
		float k = 1 - Math.Min(1, t / .45f);
		Brilho(g, HX, HY - 82, 130 + 420 * (1 - k * k), Color.FromArgb(150, 120, 255), .85f * k);
		Brilho(g, HX, HY - 82, 60 + 160 * (1 - k * k), Color.White, k * k);
		Escurece(g, Suave((t - SAIDA + .5f) / .42f));
	}

	static float Suave(float t) { t = Math.Max(0, Math.Min(1, t)); return t * t * (3 - 2 * t); }
	void Escurece(Graphics g, float a) { if (a > 0) using (var b = new SolidBrush(Color.FromArgb((int)(a * 255), 6, 3, 6))) g.FillRectangle(b, ClientRectangle); }

	void Desenha(Graphics g, bool comHeroi) {
		g.InterpolationMode = InterpolationMode.NearestNeighbor;
		g.DrawImageUnscaled(fundo, 0, 0);
		g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.InterpolationMode = InterpolationMode.HighQualityBicubic;
		float t = (float)tempo.Elapsed.TotalSeconds;
		for (int i = 0; i < 22; i++) {
			// Brasas.
			float vida = 6 + 7 * Sorte(i * 7), em = t / vida + Sorte(i * 7 + 1), k = em - (float)Math.Floor(em); int n = i * 131 + (int)em * 977;
			float a = (float)Math.Sin(k * Math.PI) * (.45f + .55f * (float)Math.Sin(t * (3 + 4 * Sorte(n + 4)) + i));
			Brilho(g, Sorte(n) * L + k * 60, A * (1.04f - k * (.5f + .5f * Sorte(n + 2))), 2.5f + 3 * Sorte(n + 3), Color.FromArgb(255, 150, 60), a);
		}
		if (comHeroi) Heroi(g, HX, HY);
		if (painel != Painel.Nenhum) {
			var r = E(PX, PY, PL, PA);
			Cheio(g, r, 16, Color.FromArgb(226, Tinta));
			using (var p = Redondo(r, 16 * s)) using (var q = new Pen(Color.FromArgb(150, 184, 148, 92), 1.6f * s)) g.DrawPath(q, p);
			if (painel == Painel.Preparo) PintaPreparo(g); else PintaOpcoes(g);
		}
		// A faixa do item escolhido, como a do jogo.
		var f = E(X - 24, Y0 + faixa * LINHA + 2, 300, LINHA - 6);
		using (var p = Redondo(new RectangleF(f.X, f.Y, f.Width * 1.4f, f.Height), 40 * s)) using (var b = new LinearGradientBrush(new RectangleF(f.X - 1, f.Y, f.Width + 2, f.Height), Ouro, Ouro, 0f)) {
			b.InterpolationColors = new ColorBlend(4) { Positions = new[] { 0f, .45f, .75f, 1f }, Colors = new[] { Color.FromArgb(242, Ouro), Color.FromArgb(236, Ouro), Color.FromArgb(120, Ouro), Color.FromArgb(0, Ouro) } };
			var antes_ = g.Clip; g.SetClip(f); g.FillPath(b, p); g.Clip = antes_;
		}
		for (int i = 0; i < lugares.Count; i++) {
			var l = lugares[i];
			if (l.Linha >= 0) { bool aqui = Math.Abs(faixa - l.Linha) < .5f; Escreve(g, l.Texto, menu, aqui ? Escuro : Papel, X, l.R.Y + 3, 320, 60, !aqui); }
			else if (l.Pilula) {
				var r = E(l.R.X, l.R.Y, l.R.Width, l.R.Height);
				Cheio(g, r, 15, l.Aceso ? Ouro : Color.FromArgb(i == sobre ? 200 : 140, Tinta));
				if (!l.Aceso) using (var p = Redondo(r, 15 * s)) using (var q = new Pen(Color.FromArgb(110, 184, 148, 92), s)) g.DrawPath(q, p);
				Centro(g, l.Texto, corpo, l.Aceso ? Escuro : Papel, r);
			} else if (l.Ajuste == null) {
				Escreve(g, l.Texto, miudo, i == sobre ? Ouro : Papel, l.R.X, l.R.Y + 2, l.R.Width + 20);
				using (var p = new Pen(Color.FromArgb(i == sobre ? 255 : 130, Ouro), s)) g.DrawLine(p, l.R.X * s, (l.R.Bottom - 2) * s, l.R.Right * s, (l.R.Bottom - 2) * s);
			}
		}
		string v = T("Versão ", "Version ") + Nova;
		if (painel == Painel.Nenhum) Escreve(g, "Breath of Embers  " + v, miudo, Color.FromArgb(190, Papel), L - 218, A - 34, 210, 30, true);
	}

	void PintaPreparo(Graphics g) {
		bool disco = motor.TemDisco; const int x = PX + 28;
		Escreve(g, T("Preparação", "Setup"), titulo, Papel, x, PY + 20);
		Escreve(g, T("Versão ", "Version ") + Nova, corpo, Fraca, PX + PL - 28 - Mede(T("Versão ", "Version ") + Nova, corpo), PY + 30);
		Etapa(g, 0, PY + 72, disco, T("O seu disco", "Your disc"), disco ? (motor.Disco != null ? Path.GetFileName(motor.Disco) : T("Já está na pasta do jogo.", "Already in the game's folder.")) : T("Breath of Fire IV de PS1, versão americana, em .bin. O arquivo é só lido.", "Breath of Fire IV for PS1, US release, as .bin. The file is only read."));
		Etapa(g, 1, PY + 137, temOdin || Pronto, "Odin", temOdin || Pronto ? T("Pronto.", "Ready.") : T("A linguagem em que o remake é escrito. Baixa 143 MB.", "The language the remake is written in. Downloads 143 MB."));
		Etapa(g, 2, PY + 202, temVs || Pronto, T("Compilador da Microsoft", "Microsoft's compiler"), temVs || Pronto ? T("Pronto.", "Ready.") : T("Gratuito, uma vez só. Baixa uns 2 GB, e o Windows pede a sua permissão.", "Free, once only. Downloads about 2 GB, and Windows asks for your permission."));
		Etapa(g, 3, PY + 267, Pronto, T("Montar o jogo", "Build the game"), Pronto ? T("Pronto.", "Ready.") : Velha != "" ? T("Instalada: ", "Installed: ") + Velha + T(". Seus saves e ajustes ficam como estão.", ". Your saves and settings stay as they are.") : T("Feito no seu PC, a partir do seu disco. De 5 a 20 minutos.", "Made on your PC, from your disc. 5 to 20 minutes."));
		bool artes = temArtes;
		Etapa(g, 4, PY + 332, artes, T("Artes em HD", "HD art"), artes ? T("Prontas.", "Ready.") : artesNoMeio && !ocupado ? T("Ficaram pela metade. Continuam de onde pararam.", "Left halfway. They pick up where they stopped.") : T("Cenários, retratos e filme, refeitos na sua placa de vídeo a partir do disco. Uma vez só, de 15 minutos a 1 hora.", "Scenery, portraits and movie, redrawn on your graphics card from the disc. Once only, 15 minutes to 1 hour."));
		const float y = PY + 402, w = PL - 56;
		if (ocupado) {
			Cheio(g, E(x, y, w, 12), 6, Color.FromArgb(120, 0, 0, 0));
			using (var p = Redondo(E(x, y, w, 12), 6 * s)) using (var q = new Pen(Color.FromArgb(110, 184, 148, 92), s)) g.DrawPath(q, p);
			float a = fracao >= 0 ? 0 : Math.Max(0, onda), z = fracao >= 0 ? (float)Math.Min(1, fracao) : Math.Min(1, onda + .3f);
			if ((z - a) * w > 12) Cheio(g, E(x + a * w, y, (z - a) * w, 12), 6, Ouro);
			Escreve(g, texto, miudo, Papel, x, y + 20, w, 44);
		} else if (erro != "") {
			Cheio(g, E(x - 8, y - 6, w + 16, 78), 8, Color.FromArgb(150, 92, 30, 22));
			using (var b = new SolidBrush(Brasa)) g.FillRectangle(b, E(x - 8, y + 2, 4, 62));
			Escreve(g, erro, miudo, Papel, x + 8, y, w - 6, 70);
		}
	}

	void Etapa(Graphics g, int n, float y, bool feito, string nome, string linha) {
		bool agora = ocupado && passo == n; const int x = PX + 28;
		var c = E(x, y + 2, 32, 32);
		using (var b = new SolidBrush(feito ? Verde : agora ? Ouro : Color.FromArgb(60, Papel))) g.FillEllipse(b, c);
		if (feito) using (var p = new Pen(Tinta, 3.2f * s) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
			g.DrawLines(p, new[] { new PointF((x + 9) * s, (y + 18.5f) * s), new PointF((x + 14.5f) * s, (y + 24) * s), new PointF((x + 23.5f) * s, (y + 12.5f) * s) });
		else Centro(g, (n + 1).ToString(), forte, agora ? Escuro : Papel, new RectangleF(c.X, c.Y + s, c.Width, c.Height));
		Escreve(g, nome, forte, agora ? Ouro : Papel, x + 48, y - 1);
		Escreve(g, linha, miudo, Fraca, x + 48, y + 22, PL - 110, 40);
	}

	void PintaOpcoes(Graphics g) {
		Escreve(g, T("Opções", "Options"), titulo, Papel, PX + 28, PY + 20);
		Escreve(g, T("Valem na próxima vez que o jogo abrir. O resto fica em Opções, dentro dele.", "They apply the next time the game opens. The rest is under Options, in the game."), miudo, Fraca, PX + 28, PY + PA - 56, PL - 56, 44);
		for (int i = 0; i < lugares.Count; i++) {
			var l = lugares[i]; if (l.Ajuste == null) continue;
			if (i == sobre) Cheio(g, E(l.R.X, l.R.Y, l.R.Width, l.R.Height), 10, Color.FromArgb(44, Ouro));
			Escreve(g, T(l.Ajuste.Pt, l.Ajuste.En), corpo, Papel, l.R.X + 10, l.R.Y + 11);
			var r = E(PX + PL * .5f, l.R.Y + 5, PL * .5f - 26, 32);
			Cheio(g, r, 16, Color.FromArgb(130, 0, 0, 0));
			Centro(g, l.Ajuste.Nome, corpo, Ouro, r);
			foreach (int d in new[] { -1, 1 }) {
				float cx = d < 0 ? r.X + 15 * s : r.Right - 15 * s, cy = r.Y + r.Height / 2;
				using (var b = new SolidBrush(i == sobre ? Ouro : Fraca)) g.FillPolygon(b, new[] { new PointF(cx + d * 4 * s, cy), new PointF(cx - d * 3 * s, cy - 5 * s), new PointF(cx - d * 3 * s, cy + 5 * s) });
			}
		}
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
		// Aberto por outro launcher (recomplauncher.json): o disco vem em --disc, e com
		// o jogo ja montado nesta versao ele abre direto, sem esta janela.
		string disco = null;
		for (int i = 0; i + 1 < a.Length; i++) if (a[i] == "--disc") disco = a[i + 1];
		if (Environment.GetEnvironmentVariable("RECOMPLAUNCHER") == "1") {
			var pronto = new Motor(pasta);
			if (pronto.VersaoInstalada != "" && pronto.VersaoInstalada == pronto.VersaoNova) {
				try { using (var p = pronto.Joga()) { p.WaitForExit(); return p.ExitCode; } } catch (Exception e) { pronto.AnotaErro(e); }
			}
		}
		bool so;
		using (new Mutex(true, "BreathOfEmbersLauncher", out so)) {
#if !TESTE
			if (!so) return 0;
#endif
			Application.EnableVisualStyles();
			Application.SetCompatibleTextRenderingDefault(false);
			var motor = new Motor(pasta);
			string recusado = "";
			if (disco != null && !motor.TemDisco) try { motor.Disco = Motor.Confere(disco); } catch (Aviso e) { recusado = e.Message; } catch (IOException) { } catch (UnauthorizedAccessException) { }
			var j = new Janela(motor);
			if (recusado != "") { j.erro = recusado; j.painel = Painel.Preparo; j.Confere(); }
#if TESTE
			string caso = a.Length > 3 ? a[3] : "";
			if (caso == "ocupado") { j.painel = Painel.Preparo; j.motor.Disco = "Breath of Fire IV.bin"; j.ocupado = true; j.passo = 3; j.fracao = -1; j.onda = .35f; j.texto = T("Compilando há 3:12. Costuma levar de 5 a 20 minutos.", "Compiling for 3:12. It usually takes 5 to 20 minutes."); j.Confere(); j.temOdin = j.temVs = true; }
			if (caso == "artes") { j.painel = Painel.Preparo; j.ocupado = true; j.passo = 4; j.fracao = .31; j.texto = T("Refazendo os cenários: 702 de 1951. Faltam uns 23 minutos.", "Redrawing the scenery: 702 of 1951. About 23 minutes left."); j.Confere(); }
			if (caso == "fazartes") { j.Shown += delegate { j.FazArtes(); }; }
			if (caso == "titulo") { motor.Titulo(); }
			if (caso == "erro") { j.painel = Painel.Preparo; j.motor.Disco = "Breath of Fire IV.bin"; File.WriteAllText(j.motor.Registro, ""); j.erro = T("Faltou memória para montar o jogo. Feche o navegador e outros programas e tente de novo.", ""); j.Confere(); }
			if (caso == "opcoes") { j.painel = Painel.Opcoes; j.escolha = 2; j.Confere(); }
			if (caso == "nada") { j.painel = Painel.Nenhum; j.Confere(); }
			if (caso == "sai") { var r = new System.Windows.Forms.Timer { Interval = 3000 }; r.Tick += delegate { r.Stop(); j.sai = j.tempo.Elapsed.TotalSeconds; }; r.Start(); }
#endif
			Application.Run(j);
		}
		return 0;
	}
}
