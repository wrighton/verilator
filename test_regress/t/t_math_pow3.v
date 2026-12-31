// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2004 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop fail=1
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module t;

  bit fail;

  typedef logic signed [7:0] s8_t;
  typedef enum logic signed [7:0] {
    E_ZERO = 8'hff ** -8'sd1,
    E_FIVE = 8'sd5
  } e_t;
  // An enum value is cast to the base type, so keeps its own signedness
  typedef enum logic [7:0] {
    U_ONE = (8'shff ** -8'sd1) + 8'sd2,
    U_SHIFT = (8'shfe >>> 1) + 8'sd3
  } u_t;
  typedef enum logic [7:0] {R[2] = 8'shff ** -8'sd2} r_t;
  typedef enum logic signed [7:0] {S[2:1] = 8'sh81 >>> 1} s_t;
  typedef enum logic [7:0] {V[2] = (8'h80 << 1) >> 1} v_t;
  typedef enum logic [2:0] {K_TWO = 4 >>> 1} k_t;
  typedef enum logic [2:0] {K[2] = 4 >>> 1} kr_t;
  // verilator lint_off WIDTHEXPAND
  typedef enum logic [15:0] {W_FOUR = 8'shfe ** 2} w_t;
  // verilator lint_on WIDTHEXPAND

  reg [7:0] a8;
  reg [6:0] a7;
  reg signed [7:0] s8;
  reg signed [63:0] qs64;
  reg [63:0] q64;
  reg [32:0] q33;

  // IEEE says for ** the size is L(i).  Thus Icarus Verilog is wrong in sizing some of the below.

  initial begin
    // verilog_format: off
    `checkh( (64'b1111 ** 64'b1110),  64'h67b6cfc1b29a21);
`ifndef NC
    `checkh( (-4'd1 ** -4'sd2),       4'h0);  //bug730
`endif
`ifndef VCS
    `checkh( (-4'd1 ** -4'd2),                4'h1);
    `checkh( (4'd15 ** 4'd14),                4'h1);
`endif
    `checkh( (64'h8765432187654321 ** 4'h1), 64'h8765432187654321);

    `checkh((-8'sh3 **  8'h3) ,  8'he5 );  // a**b  (-27)
    `checkh((-8'sh1 **  8'h2) ,  8'h1  );  // -1^odd=-1, -1^even=1
    `checkh((-8'sh1 **  8'h3) ,  8'hff );  // -1^odd=-1, -1^even=1
    `checkh(( 8'h0  **  8'h3) ,  8'h0  );  // 0
    `checkh(( 8'h1  **  8'h3) ,  8'h1  );  // 1
    `checkh(( 8'h3  **  8'h3) ,  8'h1b );  // a**b (27)
    `checkh(( 8'sh3 **  8'h3) ,  8'h1b );  // a**b (27)
    `checkh(( 8'h6  **  8'h3) ,  8'hd8 );  // a**b (216)
    `checkh(( 8'sh6 **  8'h3) ,  8'hd8 );  // a**b (216)

    `checkh((-8'sh3 **  8'sh3),  8'he5 );  // a**b
    `checkh((-8'sh1 **  8'sh2),  8'h1  );  // -1^odd=-1, -1^even=1
    `checkh((-8'sh1 **  8'sh3),  8'hff );  // -1^odd=-1, -1^even=1
    `checkh(( 8'h0  **  8'sh3),  8'h0  );  // 0
    `checkh(( 8'h1  **  8'sh3),  8'h1  );  // 1
    `checkh(( 8'h3  **  8'sh3),  8'h1b );  // a**b (27)
    `checkh(( 8'sh3 **  8'sh3),  8'h1b );  // a**b (27)
    `checkh(( 8'h6  **  8'sh3),  8'hd8 );  // a**b (216)
    `checkh(( 8'sh6 **  8'sh3),  8'hd8 );  // a**b (216)

    `checkh((-8'sh3 ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh((-8'sh1 ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh((-8'sh1 ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'h0  ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'h1  ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'h3  ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'sh3 ** -8'sh0),  8'h1 );  // a**0 always 1

    `checkh((-8'sh3 ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh((-8'sh1 ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh((-8'sh1 ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'h0  ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'h1  ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'h3  ** -8'sh0),  8'h1 );  // a**0 always 1
    `checkh(( 8'sh3 ** -8'sh0),  8'h1 );  // a**0 always 1

`ifndef NC
    `checkh((-8'sh3 ** -8'sh3),  8'h0 );  // 0 (a<-1)
`endif
`ifndef IVERILOG
    `checkh((-8'sh1 ** -8'sh2),  8'sh1 );  // -1^odd=-1, -1^even=1
    `checkh((-8'sh1 ** -8'sh3), -8'sh1 );  // -1^odd=-1, -1^even=1
`endif
//    `checkh(( 8'h0  ** -8'sh3),  8'hx );  // x
    `checkh(( 8'h1  ** -8'sh3),  8'h1 );  // 1**b always 1
`ifndef NC
    `checkh(( 8'h3  ** -8'sh3),  8'h0 );  // 0
    `checkh(( 8'sh3 ** -8'sh3),  8'h0 );  // 0
`endif
    // verilog_format: on

    // The left operand is context determined, so the result width of an assignment applies to
    // it, including nested powers, and ** is right associative
    a8 = 8'd4;
    a7 = 7'd5;
    // verilator lint_off WIDTHEXPAND
    q64 = a8 ** 4 ** 1;
    `checkh(q64, 64'h100);
    q64 = a8 ** (4 ** 1);
    `checkh(q64, 64'h100);
    q64 = (a8 ** 4) ** 1;
    `checkh(q64, 64'h100);
    q64 = a8 ** 2 ** 2 ** 1;
    `checkh(q64, 64'h100);
    q33 = a7 ** 3 ** 1;
    `checkh(q33, 33'd125);
    s8 = -8'sd2;
    qs64 = s8 ** 3 ** 1;
    `checkh(qs64, -64'sd8);
    // A signed base in an unsigned context is converted to the unsigned propagated type, so it is
    // zero-extended, and an all-ones base is 2**n-1 for a negative exponent (IEEE 1800-2023 11.8.2)
    begin
      s8_t sb;
      logic signed [6:0] s7;
      logic signed [3:0] sn;
      logic [2:0] ue;
      logic [7:0] ub;
      bit signed [3:0] bn;
      bit signed [7:0] qn[1];
      bit [3:0] qu[2];
      logic [15:0] r16;
      logic [7:0] r8;
      logic [7:0] z8;
      logic signed [15:0] rs16;
      logic [15:0] expu[3];
      logic [15:0] exps[3];
      expu = '{16'h9c40, 16'he919, 16'h5f10};
      exps = '{16'h0c40, 16'h7619, 16'hbf10};
      for (int i = 0; i < 3; ++i) begin
        // Read the operands at run time, so the powers are not folded
        void'($sscanf($sformatf("%0d %0d %0d %0d", -56 + i, 2 + i, -1 - i, i), "%d %d %d %d", sb,
                      ue, sn, z8));
        r16 = (sb ** ue) + 16'd0;
        `checkh(r16, expu[i]);
        r16 = sb ** ue;
        `checkh(r16, exps[i]);
        rs16 = (sb ** ue) + 16'sd0;
        `checkh(rs16, exps[i]);
        r8 = (8'shff ** sn) + 8'd0;
        `checkh(r8, 8'h00);
        r8 = (8'shff ** sn) + 8'sd0;
        `checkh(r8, ((i % 2) == 0) ? 8'hff : 8'h01);
        s7 = 7'(sn);
        `checkh(32'(z8) == (s7 ** s7), i == 0);
        // An unsigned base stays unsigned in a signed context
        ub = 8'hff;
        bn = sn;
        `checkh(s7 inside {8'hff ** bn}, 1'b0);
        `checkh(e_t'(ub ** sn), E_ZERO);
        `checkh(E_ZERO, 8'h00);
        `checkh(U_ONE, 8'h01);
        `checkh(U_SHIFT, 8'h02);
        `checkh(R0, 8'h01);
        `checkh(R1, 8'h02);
        `checkh(S2, 8'shc0);
        `checkh(S1, 8'shc1);
        `checkh(V0, 8'h00);
        `checkh(V1, 8'h01);
        `checkh(K_TWO, 3'd2);
        `checkh(K0, 3'd2);
        `checkh(K1, 3'd3);
        `checkh(W_FOUR, 16'h0004);
        qn[0] = 8'(sn);
        // verilator lint_off WIDTHTRUNC
        `checkh((9'sh1ff ** bn) inside {qn}, i == 0);
        qu = '{4'd0, 4'd1};
        bn = 4'(-2 - 2 * i);
        `checkh((8'shff ** bn) inside {qu}, 1'b1);
        // verilator lint_on WIDTHTRUNC
      end
    end

    // The left operand takes its sign from the context, so a signed base is zero extended in an
    // unsigned expression and sign extended in a signed expression or a plain assignment, while
    // an unsigned base is always zero extended
    begin
      logic signed [3:0] sb4;
      logic [3:0] ub4;
      logic signed [9:3] sb7;
      logic [1:0] pw;
      logic signed [1:0] spw;
      logic [15:0] u16;
      logic [14:0] u15;
      logic signed [15:0] s16;
      int u;
      pw = 2'd3;
      spw = 2'sd1;
      for (int i = -8; i < 8; ++i) begin
        u = i & 15;
        sb4 = 4'(i);
        u16 = (sb4 ** pw) + 16'd0;
        `checkh(u16, 16'(u * u * u));
        u16 = (sb4 ** spw) + 16'd0;
        `checkh(u16, 16'(u));
        s16 = (sb4 ** pw) + 16'sd0;
        `checkh(s16, 16'(i * i * i));
        u16 = sb4 ** pw;
        `checkh(u16, 16'(i * i * i));
        ub4 = 4'(i);
        s16 = ub4 ** pw;
        `checkh(s16, 16'(u * u * u));
        s16 = (ub4 ** pw) + 16'sd0;
        `checkh(s16, 16'(u * u * u));
      end
      for (int i = -64; i < 64; i += 7) begin
        u = i & 127;
        sb7 = 7'(i);
        u15 = (sb7 ** pw) + 15'd0;
        `checkh(u15, 15'(u * u * u));
      end
    end

    begin
      logic signed [32:0] sb33;
      logic [32:0] ub33;
      logic [1:0] pw;
      logic [64:0] u65;
      pw = 2'd3;
      for (int i = 0; i < 8; ++i) begin
        sb33 = -33'sd1 - 33'(i);
        ub33 = sb33;
        u65 = (sb33 ** pw) + 65'd0;
        `checkh(u65, 65'(ub33) * 65'(ub33) * 65'(ub33));
      end
    end

    // A negative exponent depends on the sign of the context: 65535 ** -1 is 0 in an unsigned
    // expression, but -1 ** -1 is -1 in a signed expression
    begin
      logic signed [15:0] sb16;
      logic signed [2:0] npw;
      logic [15:0] u16;
      logic signed [15:0] s16;
      sb16 = -16'sd1;
`ifndef IVERILOG
`ifndef NC
      for (int k = 1; k < 4; ++k) begin
        npw = 3'(-k);
        u16 = (sb16 ** npw) + 16'd0;
        `checkh(u16, 16'h0);
        s16 = (sb16 ** npw) + 16'sd0;
        `checkh(s16, k[0] ? 16'hffff : 16'h1);
      end
`endif
`endif
    end
    // verilator lint_on WIDTHEXPAND

    if (fail) $stop;
    else $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
