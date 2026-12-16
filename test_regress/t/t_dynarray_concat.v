// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`ifdef VERILATOR
 `define stop $stop
`else
 `define stop
`endif
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

module t;

  int da[][2] = '{};
  int da2[][2] = '{'{1, 2}};

  int dd[][] = '{};
  int dd1[][] = '{'{1}};
  int dd2[][] = '{'{1, 2}};

  int dq[][$] = '{};
  int dq1[][$] = '{'{1}};
  int dq2[][$] = '{'{1, 2}};

  int qa[$][2] = '{};
  int qa2[$][2] = '{'{1, 2}};

  int qd[$][] = '{};
  int qd1[$][] = '{'{1}};
  int qd2[$][] = '{'{1, 2}};

  int qq[$][$] = '{};
  int qq1[$][$] = '{'{1}};
  int qq2[$][$] = '{'{1, 2}};

  initial begin
    `checkp(da, "'{}");
    `checkp(da2, "'{'{'h1, 'h2}}");

    `checkp(dd, "'{}");
    `checkp(dd1, "'{'{'h1}}");
    `checkp(dd2, "'{'{'h1, 'h2}}");

    `checkp(dq, "'{}");
    `checkp(dq1, "'{'{'h1}}");
    `checkp(dq2, "'{'{'h1, 'h2}}");

    `checkp(qa, "'{}");
    `checkp(qa2, "'{'{'h1, 'h2}}");

    `checkp(qd, "'{}");
    `checkp(qd1, "'{'{'h1}}");
    `checkp(qd2, "'{'{'h1, 'h2}}");

    `checkp(qq, "'{}");
    `checkp(qq1, "'{'{'h1}}");
    `checkp(qq2, "'{'{'h1, 'h2}}");

    begin  // Braces cast to a queue are an unpacked array concatenation
      typedef int iq_t[$];
      automatic iq_t a = '{1, 2};
      iq_t q;
      q = iq_t'({a, 3});
      `checkp(q, "'{'h1, 'h2, 'h3}");
      q = iq_t'({a});
      `checkp(q, "'{'h1, 'h2}");
    end

    begin  // An item that is an assignment pattern of an integral type is one element
      typedef logic [6:0] w7_t;
      logic [6:0] q[$];
      logic [6:0] d[];
      automatic logic [6:0] v = 7'h15;
      q = {w7_t'{default: 1'b1}, v};
      `checkp(q, "'{'h7f, 'h15}");
      d = {v, w7_t'{default: 1'b0}};
      `checkp(d, "'{'h15, 'h0}");
    end
    begin  // Braces in the operands of a conditional item are a vector or string concatenation
      automatic string a = "a";
      automatic string b = "b";
      string s[$];
      automatic logic [6:0] x = 7'h12;
      automatic logic [6:0] y = 7'h34;
      logic [13:0] d[];
      automatic int q[$] = '{7, 8};
      automatic int v[$] = '{9};
      int r[$];
      automatic bit sel = 1'b1;
      automatic bit sel2 = 1'b0;
      s = {sel ? {a, b} : {b, a}, "z"};
      `checkp(s, "'{\"ab\", \"z\"}");
      s = {"x", sel2 ? "q" : (sel ? {b, a} : {a, b})};
      `checkp(s, "'{\"x\", \"ba\"}");
      sel = 1'b0;
      s = {sel ? {a, b} : {b, a}, "z"};
      `checkp(s, "'{\"ba\", \"z\"}");
      d = {sel ? {x, y} : {y, x}, 14'h5};
      `checkp(d, "'{'h1a12, 'h5}");
      d = {sel ? {x, y} : 14'h0, 14'h5};
      `checkp(d, "'{'h0, 'h5}");
      // A conditional item whose operands are arrays of the elements is spliced
      r = {sel ? q : v, 3};
      `checkp(r, "'{'h9, 'h3}");
      sel = 1'b1;
      r = {sel ? q : v, 3};
      `checkp(r, "'{'h7, 'h8, 'h3}");
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
