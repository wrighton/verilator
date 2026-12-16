// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  localparam int N = 3;

  int n = 4;
  int zero = 0;
  byte b = 8'h10;

  int decl[] = new[3] ('{1: 13, default: 14});

  class Base;
    int v;
    function new(int v);
      this.v = v;
    endfunction
  endclass
  class Sub extends Base;
    function new(int v);
      super.new(v);
    endfunction
  endclass

  initial begin
    automatic int ad[] = new[n] ('{default: 1});
    `checkh(ad.size, 4);
    `checkh(ad[0], 'h1);
    `checkh(ad[1], 'h1);
    `checkh(ad[2], 'h1);
    `checkh(ad[3], 'h1);

    `checkh(decl.size, 3);
    `checkh(decl[0], 'he);
    `checkh(decl[1], 'hd);
    `checkh(decl[2], 'he);

    begin  // new[size]('{index: value, default: value}), indices beyond the size are ignored
      localparam int K = 2;
      int a[];
      a = new[n] ('{12: 2, default: 3});
      `checkh(a.size, 4);
      `checkh(a[0], 'h3);
      `checkh(a[1], 'h3);
      `checkh(a[2], 'h3);
      `checkh(a[3], 'h3);
      a = new[n] ('{1: 5, 3: 6, 4: 7});
      `checkh(a.size, 4);
      `checkh(a[0], 'h0);
      `checkh(a[1], 'h5);
      `checkh(a[2], 'h0);
      `checkh(a[3], 'h6);
      a = new[N] ('{default: 9});
      `checkh(a.size, 3);
      `checkh(a[0], 'h9);
      `checkh(a[1], 'h9);
      `checkh(a[2], 'h9);
      a = new[zero] ('{0: 11, default: 12});
      `checkh(a.size, 0);
      a = new[n + 1] ('{2: n, default: n * 2});
      `checkh(a.size, 5);
      `checkh(a[0], 'h8);
      `checkh(a[1], 'h8);
      `checkh(a[2], 'h4);
      `checkh(a[3], 'h8);
      `checkh(a[4], 'h8);
      // Identifier keys
      a = new[3] ('{K: 4});
      `checkh(a.size, 3);
      `checkh(a[0], 'h0);
      `checkh(a[1], 'h0);
      `checkh(a[2], 'h4);
      // Keys alone, other elements have the default value of the type
      a = new[3] ('{2: 4});
      `checkh(a.size, 3);
      `checkh(a[0], 'h0);
      `checkh(a[1], 'h0);
      `checkh(a[2], 'h4);
      // Positional members only, the initializer is padded or truncated
      a = new[n] ('{1, 2});
      `checkh(a.size, 4);
      `checkh(a[0], 'h1);
      `checkh(a[1], 'h2);
      `checkh(a[2], 'h0);
      `checkh(a[3], 'h0);
      a = new[1] ('{1, 2});
      `checkh(a.size, 1);
      `checkh(a[0], 'h1);
    end

    begin  // The default applies to the elements of aggregate elements
      typedef struct {
        int x;
        byte y;
      } s_t;
      int ua[][2];
      s_t sta[];
      ua = new[2] ('{1: '{15, 16}, default: 17});
      `checkh(ua.size, 2);
      `checkh(ua[0][0], 17);
      `checkh(ua[0][1], 17);
      `checkh(ua[1][0], 15);
      `checkh(ua[1][1], 16);
      sta = new[2] ('{0: '{x: 18, y: 19}, default: 20});
      `checkh(sta.size, 2);
      `checkh(sta[0].x, 18);
      `checkh(sta[0].y, 19);
      `checkh(sta[1].x, 20);
      `checkh(sta[1].y, 20);
    end

    begin  // Element types
      bit [3:0] wstrb[];
      byte ba[];
      string sa[];
      logic [95:0] wa[];
      wstrb = new[N] ('{default: {32 / 8{1'b1}}});
      `checkh(wstrb.size, 3);
      `checkh(wstrb[0], 'hf);
      `checkh(wstrb[1], 'hf);
      `checkh(wstrb[2], 'hf);
      // Non-constant values whose expression is wider than the element
      ba = new[n] ('{1: b + 8'h1, default: b});
      `checkh(ba.size, 4);
      `checkh(ba[0], 'h10);
      `checkh(ba[1], 'h11);
      `checkh(ba[2], 'h10);
      `checkh(ba[3], 'h10);
      sa = new[N] ('{1: "one", default: "def"});
      `checkh(sa.size, 3);
      `checks(sa[0], "def");
      `checks(sa[1], "one");
      `checks(sa[2], "def");
      wa = new[N] ('{2: 96'h1_00000000_00000002, default: 96'hf_0000000e_0000000d});
      `checkh(wa.size, 3);
      `checkh(wa[0], 96'hf_0000000e_0000000d);
      `checkh(wa[1], 96'hf_0000000e_0000000d);
      `checkh(wa[2], 96'h1_00000000_00000002);
    end

    begin  // Values are truncated to the element width
      bit [3:0] c4;
      bit [3:0] q4[$];
      bit [3:0] d4[];
      c4 = 4'($urandom_range(15, 15));
      q4 = {c4 + 4'd2};
      `checkh(q4[0], 4'h1);
      d4 = new[2] ('{0: c4 + 4'd2, default: c4 + 4'd3});
      `checkh(d4[0], 4'h1);
      `checkh(d4[1], 4'h2);
    end

    begin  // Concatenation of values and arrays
      int q[$];
      int a[];
      byte bq[$];
      int fixed[2];
      q = {1, 2};
      q = {0, q, 3, q};
      `checkh(q.size, 6);
      `checkh(q[0], 'h0);
      `checkh(q[1], 'h1);
      `checkh(q[2], 'h2);
      `checkh(q[3], 'h3);
      `checkh(q[4], 'h1);
      `checkh(q[5], 'h2);
      a = {7, 8};
      a = {a[0], a, 6};
      `checkh(a.size, 4);
      `checkh(a[0], 'h7);
      `checkh(a[1], 'h7);
      `checkh(a[2], 'h8);
      `checkh(a[3], 'h6);
      bq = '{b + 8'h1};
      bq = {bq, b + 8'h2};
      `checkh(bq.size, 2);
      `checkh(bq[0], 'h11);
      `checkh(bq[1], 'h12);
      fixed = '{1, 2};
      a = {7, fixed, 8};
      `checkh(a.size, 4);
      `checkh(a[0], 'h7);
      `checkh(a[1], 'h1);
      `checkh(a[2], 'h2);
      `checkh(a[3], 'h8);
      q = {fixed, q};
      `checkh(q.size, 8);
      `checkh(q[0], 'h1);
      `checkh(q[1], 'h2);
      `checkh(q[2], 'h0);
      `checkh(q[3], 'h1);
      `checkh(q[4], 'h2);
      `checkh(q[5], 'h3);
      `checkh(q[6], 'h1);
      `checkh(q[7], 'h2);
    end

    begin  // IEEE 1800-2023 7.6
      string d[1:5];
      string p[];
      d = '{"a", "b", "c", "d", "e"};
      p = {d[1:3], "hello", d[4:5]};
      `checkh(p.size, 6);
      `checks(p[0], "a");
      `checks(p[1], "b");
      `checks(p[2], "c");
      `checks(p[3], "hello");
      `checks(p[4], "d");
      `checks(p[5], "e");
    end

    begin  // Arrays of arrays
      typedef int T_QI[$];
      T_QI jagged[$];
      int u[$][2];
      int da[3][];
      // IEEE 1800-2023 10.10.3
      jagged = '{{1}, T_QI'{2, 3, 4}, {5, 6}};
      `checkh(jagged[0].size, 1);
      `checkh(jagged[0][0], 'h1);
      `checkh(jagged[1].size, 3);
      `checkh(jagged[1][0], 'h2);
      `checkh(jagged[1][1], 'h3);
      `checkh(jagged[1][2], 'h4);
      `checkh(jagged[2].size, 2);
      `checkh(jagged[2][0], 'h5);
      `checkh(jagged[2][1], 'h6);
      // A queue is an element, a queue of queues is spliced
      jagged = {jagged, T_QI'{7}};
      `checkh(jagged[3].size, 1);
      `checkh(jagged[3][0], 'h7);
      jagged = {jagged, jagged};
      `checkh(jagged.size, 8);
      `checkh(jagged[7].size, 1);
      `checkh(jagged[7][0], 'h7);
      u = '{'{1, 2}, '{3, 4}};
      `checkh(u.size, 2);
      `checkh(u[0][0], 1);
      `checkh(u[0][1], 2);
      `checkh(u[1][0], 3);
      `checkh(u[1][1], 4);
      // Empty unpacked array concatenation items
      jagged = '{{1}, {}, T_QI'{2, 3, 4}, {}};
      `checkh(jagged.size, 4);
      `checkh(jagged[0].size, 1);
      `checkh(jagged[1].size, 0);
      `checkh(jagged[2].size, 3);
      `checkh(jagged[3].size, 0);
      da = '{{}, {7}, {}};
      `checkh(da[0].size, 0);
      `checkh(da[1].size, 1);
      `checkh(da[1][0], 'h7);
      `checkh(da[2].size, 0);
    end

    begin  // A fixed-size array as an element of a queue of queues
      int fa[2];
      int qq[$][$];
      fa = '{1, 2};
      qq = '{fa};
      qq = {qq, fa};
      `checkh(qq.size, 2);
      `checkh(qq[1].size, 2);
      `checkh(qq[1][0], 1);
      `checkh(qq[1][1], 2);
    end

    begin  // Bounded queues
      typedef int T_B[$:1];
      int bounded[$:1];
      int q[$];
      // Elements beyond the bound are ignored
      bounded = {1, 2, 3};
      `checkh(bounded.size, 2);
      `checkh(bounded[0], 'h1);
      `checkh(bounded[1], 'h2);
      q = {T_B'{1, 2, 3}, 9};
      `checkh(q.size, 3);
      `checkh(q[0], 'h1);
      `checkh(q[1], 'h2);
      `checkh(q[2], 'h9);
      // Queues of a different bound
      q = {bounded, 9};
      `checkh(q.size, 3);
      `checkh(q[0], 'h1);
      `checkh(q[1], 'h2);
      `checkh(q[2], 'h9);
      bounded = {8, q};
      `checkh(bounded.size, 2);
      `checkh(bounded[0], 'h8);
      `checkh(bounded[1], 'h1);
    end

    begin  // Arrays to splice of another type
      typedef int T_QI[$];
      typedef byte T_QB[$];
      typedef byte T_DB[];
      int q[$];
      int a[];
      q = {T_QI'{}, 1};
      `checkh(q.size, 1);
      `checkh(q[0], 'h1);
      // Elements of another element type are converted
      // verilator lint_off WIDTHEXPAND
      q = {T_QB'{-8'sd1, 8'sd2}, 3};
      `checkh(q.size, 3);
      `checkh(q[0], 'hffffffff);
      `checkh(q[1], 'h2);
      `checkh(q[2], 'h3);
      // verilator lint_off WIDTHTRUNC
      q = {T_QB'{300}, 3};
      // verilator lint_on WIDTHTRUNC
      `checkh(q.size, 2);
      `checkh(q[0], 'h2c);
      `checkh(q[1], 'h3);
      // A dynamic array to splice into a queue, and the reverse
      q = {T_DB'{-8'sd1}, 5};
      `checkh(q.size, 2);
      `checkh(q[0], 'hffffffff);
      `checkh(q[1], 'h5);
      a = {T_QB'{-8'sd2}, T_QI'{7}};
      `checkh(a.size, 2);
      `checkh(a[0], 'hfffffffe);
      `checkh(a[1], 'h7);
      // verilator lint_on WIDTHEXPAND
    end

    begin  // Class handles
      Base cq[$];
      Sub sub;
      Sub sq[$];
      Sub suba[2];
      sub = new(21);
      // Converted to the element type, null is an element
      cq = {cq, sub, null};
      `checkh(cq.size, 2);
      `checkh(cq[0].v, 21);
      `checkh(cq[1] == null, 1'b1);
      // Queues and arrays of a derived class to splice
      sq = {sub};
      cq = {sub, sq};
      `checkh(cq.size, 2);
      `checkh(cq[1].v, 21);
      suba = '{sub, sub};
      cq = {cq, suba};
      `checkh(cq.size, 4);
      `checkh(cq[3].v, 21);
      // A fixed-size array of class handles as an element
      begin
        Base qa[$][$];
        qa = {suba};
        `checkh(qa.size, 1);
        `checkh(qa[0].size, 2);
        `checkh(qa[0][1].v, 21);
      end
      // A queue of a derived class as an element
      begin
        Base qq[$][$];
        qq = {qq, sq};
        `checkh(qq.size, 1);
        `checkh(qq[0].size, 1);
        `checkh(qq[0][0].v, 21);
      end
    end

    begin  // Rows of another range are assigned by position (IEEE 1800-2023 7.6, 10.10)
      typedef int up_t[0:1];
      typedef int down_t[1:0];
      typedef int up12_t[1:2];
      int d[][0:1];
      int q[$][0:1];
      int f[2][0:1];
      int fd[1:0][0:1];
      up_t td[];
      int tq[$][1:0];
      int td2[][1:0];
      down_t tt[$];
      up12_t tb[$];
      d = new[2];
      foreach (d[i, j]) d[i][j] = i * 10 + j + $urandom_range(0, 0);
      tq = {d};
      `checkh(tq[0][1], 0);
      `checkh(tq[0][0], 1);
      `checkh(tq[1][1], 10);
      q = d;
      td2 = {q, d};
      `checkh(td2.size, 4);
      `checkh(td2[2][1], 0);
      `checkh(td2[3][0], 11);
      f[0] = '{20, 21};
      f[1] = '{22, 23};
      tq = {f};
      `checkh(tq[0][1], 20);
      `checkh(tq[1][0], 23);
      fd[1] = '{30, 31};
      fd[0] = '{32, 33};
      tq = {fd};
      `checkh(tq[0][1], 30);
      `checkh(tq[1][0], 33);
      tt = {d};
      `checkh(tt[0][1], 0);
      td = {d};
      tq = {td};
      `checkh(tq[1][1], 10);
      tb = {d};
      `checkh(tb[0][1], 0);
      `checkh(tb[1][2], 11);
    end

    begin  // Rows of an equivalent element type of another name (IEEE 1800-2023 6.22.2)
      typedef struct packed signed {
        bit [3:0] hi;
        bit [3:0] lo;
      } ps_t;
      byte b[][0:1];
      bit signed [7:0] z[$][1:0];
      ps_t ps[$][1:0];
      int i[][0:1];
      bit signed [31:0] bi[$][1:0];
      integer g[][0:1];
      logic signed [31:0] lg[$][1:0];
      b = new[1];
      b[0][0] = 8'sd13 + 8'($urandom_range(0, 0));
      b[0][1] = 8'sd29;
      z = {b};
      `checkh(z[0][1], 8'sd13);
      `checkh(z[0][0], 8'sd29);
      ps = {b};
      `checkh(ps[0][1], 8'sd13);
      `checkh(ps[0][0], 8'sd29);
      i = new[1];
      i[0][0] = 31 + $urandom_range(0, 0);
      i[0][1] = 37;
      bi = {i};
      `checkh(bi[0][1], 31);
      `checkh(bi[0][0], 37);
      g = new[1];
      g[0][0] = 41 + $urandom_range(0, 0);
      g[0][1] = 43;
      lg = {g};
      `checkh(lg[0][1], 41);
      `checkh(lg[0][0], 43);
    end

    begin  // Rows of an enum element type
      typedef enum {
        A,
        B,
        C
      } e_t;
      e_t v[][0:1];
      e_t t[$][1:0];
      v = new[1];
      v[0][0] = e_t'(1 + $urandom_range(0, 0));
      v[0][1] = C;
      t = {v};
      `checkh(t[0][1], B);
      `checkh(t[0][0], C);
    end

    begin  // Rows of two dimensions, reversed in both or only in the inner one
      int d2[][0:1][0:1];
      int qb[$][1:0][1:0];
      int qi[$][0:1][1:0];
      d2 = new[1];
      foreach (d2[i, j, k]) d2[i][j][k] = j * 2 + k + 1 + $urandom_range(0, 0);
      qb = {d2};
      `checkh(qb[0][1][1], 1);
      `checkh(qb[0][0][0], 4);
      qi = {d2};
      `checkh(qi[0][0][1], 1);
      `checkh(qi[0][1][0], 4);
    end

    begin  // A parameter as an item
      localparam int PR[$][0:1] = '{'{1, 2}, '{3, 4}};
      int tr[$][1:0];
      tr = {PR};
      `checkh(tr[0][1], 1);
      `checkh(tr[1][0], 4);
    end

    begin  // Items whose elements are of another type are copied as before
      localparam bit signed [7:0] PS[$] = '{8'shfe};
      localparam bit [7:0] QS[$] = {PS};
      bit [3:0] a[$];
      bit [7:0] q[$];
      `checkh(QS[0], 8'hfe);
      a = '{4'he};
      q = {a};
      `checkh(q[0], 8'h0e);
    end

    begin  // Rows of another range below another dynamic dimension or a fixed-size one
      typedef int up_t[0:1];
      typedef int down_t[1:0];
      typedef up_t ups_t[];
      typedef down_t downs_t[];
      int nest[][][0:1];
      int tnest[$][][1:0];
      ups_t cells[][0:1];
      downs_t tcells[$][1:0];
      nest = new[1];
      nest[0] = new[2];
      foreach (nest[0][j]) nest[0][j] = '{j * 10 + 1, j * 10 + 2};
      tnest = {nest};
      `checkh(tnest[0][1][1], 11);
      `checkh(tnest[0][1][0], 12);
      cells = new[1];
      cells[0][0] = new[1];
      cells[0][1] = new[1];
      cells[0][0][0] = '{31, 42};
      cells[0][1][0] = '{55, 76};
      tcells = {cells};
      `checkh(tcells[0][1][0][1], 31);
      `checkh(tcells[0][1][0][0], 42);
      `checkh(tcells[0][0][0][1], 55);
      `checkh(tcells[0][0][0][0], 76);
    end
    // Also those of an element, or of item rows that are fixed-size arrays or queues
    begin
      int nest[][][0:1];
      int e[][0:1];
      int tn[$][][1:0];
      int m[][0:1][][0:2];
      int n2[$][0:1][][2:0];
      int qr[][$][0:1];
      int tqr[$][$][1:0];
      nest = new[2];
      foreach (nest[i]) begin
        nest[i] = new[1];
        nest[i][0] = '{i * 100 + 1, i * 100 + 2};
      end
      e = nest[1];
      tn = {e};
      `checkh(tn[0][0][1], 101);
      tn = {nest[1], nest[0]};
      `checkh(tn[0][0][1], 101);
      `checkh(tn[1][0][0], 2);
      m = new[1];
      foreach (m[0][j]) begin
        m[0][j] = new[1];
        m[0][j][0] = '{j * 10 + 1, j * 10 + 2, j * 10 + 3};
      end
      n2 = {m};
      `checkh(n2[0][1][0][2], 11);
      `checkh(n2[0][1][0][0], 13);
      qr = new[1];
      qr[0].push_back('{21, 22});
      tqr = {qr};
      `checkh(tqr[0][0][1], 21);
    end
    // Not yet rows below a bounded queue that is an element
    begin
      int ba[][$:2][0:1];
      int bq[$][$:2][1:0];
      ba = new[1];
      ba[0] = '{'{11, 12}};
      bq = {ba};
      `checkh(bq[0].size(), 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
