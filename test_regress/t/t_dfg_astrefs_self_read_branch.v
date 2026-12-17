// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always_comb that DFG does not convert reads a net computed from a variable it writes,
// but only in a branch that cannot run in the same run as the branch writing it, so it needs
// no temporary, and builds with no warning

module t;

  // A process calling this is not converted to DFG
  function automatic logic [7:0] id(input logic [7:0] v);
    // verilator no_inline_task
    return v;
  endfunction

  logic [7:0] a;
  logic [7:0] b;
  logic [1:0] s;
  logic e;
  logic f;

  // Test: the read is in the 'then' branch, the write in the 'else' branch
  logic [7:0] y1;
  logic [7:0] z1;
  wire [7:0] w1 = y1 + 8'd1;
  always_comb begin
    y1 = a;
    z1 = 8'd0;
    if (e) z1 = id(w1);
    else y1 = b;
  end

  // Test: the read is in the 'else' branch, the write in the 'then' branch
  logic [7:0] y2;
  logic [7:0] z2;
  wire [7:0] w2 = y2 ^ 8'h5a;
  always_comb begin
    y2 = a;
    z2 = 8'd0;
    if (e) y2 = b;
    else z2 = id(w2);
  end

  // Test: nested branches, the write in the other branch of the inner and of the outer 'if'
  logic [7:0] y3;
  logic [7:0] z3;
  wire [7:0] w3 = y3 - 8'd3;
  always_comb begin
    y3 = a;
    z3 = 8'd0;
    if (e) begin
      if (f) z3 = id(w3);
      else y3 = b;
    end
    else begin
      y3 = ~b;
    end
  end

  // Test: the read is in a case item, the writes in the items before and after it
  logic [7:0] y4;
  logic [7:0] z4;
  wire [7:0] w4 = y4 + 8'd4;
  always_comb begin
    y4 = a;
    z4 = 8'd0;
    case (s)
      2'd0: y4 = b;
      2'd1: z4 = id(w4);
      2'd2: y4 = ~b;
      default: y4 = b ^ 8'h0f;
    endcase
  end

  // Test: as above, in a unique case
  logic [7:0] y5;
  logic [7:0] z5;
  wire [7:0] w5 = y5 ^ 8'hc3;
  always_comb begin
    y5 = a;
    z5 = 8'd0;
    unique case (s)
      2'd0: y5 = b;
      2'd1: y5 = ~b;
      2'd2: z5 = id(w5);
      2'd3: y5 = b + 8'd1;
    endcase
  end

  // Test: as above, in a priority case
  logic [7:0] y6;
  logic [7:0] z6;
  wire [7:0] w6 = y6 + 8'd6;
  always_comb begin
    y6 = a;
    z6 = 8'd0;
    priority case (1'b1)
      s == 2'd0: z6 = id(w6);
      s == 2'd1: y6 = b;
      default: y6 = ~b;
    endcase
  end

  // Test: as above, in a unique if and a priority if
  logic [7:0] y7;
  logic [7:0] z7;
  logic [7:0] q7;
  wire [7:0] w7 = y7 ^ 8'h77;
  always_comb begin
    y7 = a;
    z7 = 8'd0;
    q7 = 8'd0;
    unique if (s == 2'd0) y7 = b;
    else if (s == 2'd1) z7 = id(w7);
    else y7 = ~b;
    priority if (s == 2'd2) q7 = 8'd2;
    else if (s == 2'd3) q7 = 8'd1;
    else q7 = 8'd0;
  end

  // Test: an array element read in one branch and written in the other, after a write of it
  logic [7:0] u8[2];
  wire [7:0] x8 = u8[1];
  always_comb begin
    u8[1] = a;
    if (e) u8[0] = id(x8);
    else begin
      u8[1] = 8'd0;
      u8[0] = 8'd0;
    end
  end

  // Test: the read is after branches writing many elements in turn
  logic [7:0] u9[20];
  logic [7:0] z9;
  wire [7:0] w9 = u9[0] ^ u9[5] ^ u9[19];
  always_comb begin
    for (int i = 0; i < 20; ++i) u9[i] = 8'(i);
    case (5'(a))
      5'd0: u9[0] = b;
      5'd1: u9[1] = b;
      5'd2: u9[2] = b;
      5'd3: u9[3] = b;
      5'd4: u9[4] = b;
      5'd5: u9[5] = b;
      5'd6: u9[6] = b;
      5'd7: u9[7] = b;
      5'd8: u9[8] = b;
      5'd9: u9[9] = b;
      5'd10: u9[10] = b;
      5'd11: u9[11] = b;
      5'd12: u9[12] = b;
      5'd13: u9[13] = b;
      5'd14: u9[14] = b;
      5'd15: u9[15] = b;
      5'd16: u9[16] = b;
      5'd17: u9[17] = b;
      5'd18: u9[18] = b;
      default: u9[19] = b;
    endcase
    z9 = id(w9);
  end

  // Test: an always_latch that may loop forever, which it does not here, reading a net
  // computed from a variable it wrote before
  logic [14:0] y10;
  logic [14:0] z10;
  logic [14:0] q10;
  wire [14:0] w10 = y10 + 15'd7;
  always_latch begin
    y10 = {7'd0, a};
    z10 = w10;
    if (f) q10 = y10;
    // verilator lint_off INFINITELOOP
    if (y10 == 15'h7fff) forever z10 = z10 + 15'd1;
    // verilator lint_on INFINITELOOP
  end

  // Test: the reads are in case items, each of many other items writing what they read
  logic [7:0] y11_0;
  logic [7:0] y11_1;
  logic [7:0] z11[36];
  wire [7:0] w11_0 = y11_0 + 8'd0;
  wire [7:0] w11_1 = y11_1 + 8'd1;
  wire [7:0] w11_2 = y11_0 + 8'd2;
  wire [7:0] w11_3 = y11_1 + 8'd3;
  wire [7:0] w11_4 = y11_0 + 8'd4;
  wire [7:0] w11_5 = y11_1 + 8'd5;
  wire [7:0] w11_6 = y11_0 + 8'd6;
  wire [7:0] w11_7 = y11_1 + 8'd7;
  wire [7:0] w11_8 = y11_0 + 8'd8;
  wire [7:0] w11_9 = y11_1 + 8'd9;
  wire [7:0] w11_10 = y11_0 + 8'd10;
  wire [7:0] w11_11 = y11_1 + 8'd11;
  wire [7:0] w11_12 = y11_0 + 8'd12;
  wire [7:0] w11_13 = y11_1 + 8'd13;
  wire [7:0] w11_14 = y11_0 + 8'd14;
  wire [7:0] w11_15 = y11_1 + 8'd15;
  wire [7:0] w11_16 = y11_0 + 8'd16;
  wire [7:0] w11_17 = y11_1 + 8'd17;
  wire [7:0] w11_18 = y11_0 + 8'd18;
  wire [7:0] w11_19 = y11_1 + 8'd19;
  wire [7:0] w11_20 = y11_0 + 8'd20;
  wire [7:0] w11_21 = y11_1 + 8'd21;
  wire [7:0] w11_22 = y11_0 + 8'd22;
  wire [7:0] w11_23 = y11_1 + 8'd23;
  wire [7:0] w11_24 = y11_0 + 8'd24;
  wire [7:0] w11_25 = y11_1 + 8'd25;
  wire [7:0] w11_26 = y11_0 + 8'd26;
  wire [7:0] w11_27 = y11_1 + 8'd27;
  wire [7:0] w11_28 = y11_0 + 8'd28;
  wire [7:0] w11_29 = y11_1 + 8'd29;
  wire [7:0] w11_30 = y11_0 + 8'd30;
  wire [7:0] w11_31 = y11_1 + 8'd31;
  wire [7:0] w11_32 = y11_0 + 8'd32;
  wire [7:0] w11_33 = y11_1 + 8'd33;
  wire [7:0] w11_34 = y11_0 + 8'd34;
  wire [7:0] w11_35 = y11_1 + 8'd35;
  always_comb begin
    y11_0 = a;
    y11_1 = a;
    for (int k = 0; k < 36; ++k) z11[k] = 8'd0;
    case (6'(b))
      6'd0: begin
        z11[0] = id(w11_0);
        y11_1 = b ^ 8'd0;
      end
      6'd1: begin
        z11[1] = id(w11_1);
        y11_0 = b ^ 8'd1;
      end
      6'd2: begin
        z11[2] = id(w11_2);
        y11_1 = b ^ 8'd2;
      end
      6'd3: begin
        z11[3] = id(w11_3);
        y11_0 = b ^ 8'd3;
      end
      6'd4: begin
        z11[4] = id(w11_4);
        y11_1 = b ^ 8'd4;
      end
      6'd5: begin
        z11[5] = id(w11_5);
        y11_0 = b ^ 8'd5;
      end
      6'd6: begin
        z11[6] = id(w11_6);
        y11_1 = b ^ 8'd6;
      end
      6'd7: begin
        z11[7] = id(w11_7);
        y11_0 = b ^ 8'd7;
      end
      6'd8: begin
        z11[8] = id(w11_8);
        y11_1 = b ^ 8'd8;
      end
      6'd9: begin
        z11[9] = id(w11_9);
        y11_0 = b ^ 8'd9;
      end
      6'd10: begin
        z11[10] = id(w11_10);
        y11_1 = b ^ 8'd10;
      end
      6'd11: begin
        z11[11] = id(w11_11);
        y11_0 = b ^ 8'd11;
      end
      6'd12: begin
        z11[12] = id(w11_12);
        y11_1 = b ^ 8'd12;
      end
      6'd13: begin
        z11[13] = id(w11_13);
        y11_0 = b ^ 8'd13;
      end
      6'd14: begin
        z11[14] = id(w11_14);
        y11_1 = b ^ 8'd14;
      end
      6'd15: begin
        z11[15] = id(w11_15);
        y11_0 = b ^ 8'd15;
      end
      6'd16: begin
        z11[16] = id(w11_16);
        y11_1 = b ^ 8'd16;
      end
      6'd17: begin
        z11[17] = id(w11_17);
        y11_0 = b ^ 8'd17;
      end
      6'd18: begin
        z11[18] = id(w11_18);
        y11_1 = b ^ 8'd18;
      end
      6'd19: begin
        z11[19] = id(w11_19);
        y11_0 = b ^ 8'd19;
      end
      6'd20: begin
        z11[20] = id(w11_20);
        y11_1 = b ^ 8'd20;
      end
      6'd21: begin
        z11[21] = id(w11_21);
        y11_0 = b ^ 8'd21;
      end
      6'd22: begin
        z11[22] = id(w11_22);
        y11_1 = b ^ 8'd22;
      end
      6'd23: begin
        z11[23] = id(w11_23);
        y11_0 = b ^ 8'd23;
      end
      6'd24: begin
        z11[24] = id(w11_24);
        y11_1 = b ^ 8'd24;
      end
      6'd25: begin
        z11[25] = id(w11_25);
        y11_0 = b ^ 8'd25;
      end
      6'd26: begin
        z11[26] = id(w11_26);
        y11_1 = b ^ 8'd26;
      end
      6'd27: begin
        z11[27] = id(w11_27);
        y11_0 = b ^ 8'd27;
      end
      6'd28: begin
        z11[28] = id(w11_28);
        y11_1 = b ^ 8'd28;
      end
      6'd29: begin
        z11[29] = id(w11_29);
        y11_0 = b ^ 8'd29;
      end
      6'd30: begin
        z11[30] = id(w11_30);
        y11_1 = b ^ 8'd30;
      end
      6'd31: begin
        z11[31] = id(w11_31);
        y11_0 = b ^ 8'd31;
      end
      6'd32: begin
        z11[32] = id(w11_32);
        y11_1 = b ^ 8'd32;
      end
      6'd33: begin
        z11[33] = id(w11_33);
        y11_0 = b ^ 8'd33;
      end
      6'd34: begin
        z11[34] = id(w11_34);
        y11_1 = b ^ 8'd34;
      end
      6'd35: begin
        z11[35] = id(w11_35);
        y11_0 = b ^ 8'd35;
      end
      default: ;
    endcase
  end

  // Test: the read is first in the 'else' branch, the write last in the 'then' branch
  logic [7:0] q12;
  logic [7:0] y12;
  logic [7:0] z12;
  wire [7:0] w12 = y12 ^ 8'h3c;
  always_comb begin
    q12 = id(a);
    y12 = a;
    z12 = 8'd0;
    if (e) y12 = b;
    else z12 = w12;
  end

  // Test: an always_latch reading a net computed from what it holds, after writing it or not,
  // with the hold read before or after the write, in a branch
  logic [7:0] q13;
  logic [7:0] y13;
  logic [7:0] z13;
  wire [7:0] w13 = q13 + 8'd1;
  always_latch begin
    if (e) q13 = b;
    z13 = id(q13);
    y13 = w13;
  end
  logic [7:0] q14;
  logic [7:0] y14;
  logic [7:0] z14;
  wire [7:0] w14 = q14 + 8'd2;
  always_latch begin
    if (!e) z14 = id(q14);
    else q14 = a;
    y14 = w14;
  end

  // Test: the read is in a branch, exclusive with later writes of what its expression reads,
  // which reads many elements
  logic [7:0] u15[17];
  logic [7:0] y15;
  logic [7:0] z15;
  wire [7:0] w15 = u15[0] + u15[1] + u15[2] + u15[3] + u15[4] + u15[5] + u15[6] + u15[7] + u15[8] + u15[9] + u15[10] + u15[11] + u15[12] + u15[13] + u15[14] + u15[15] + u15[16];
  always_comb begin
    for (int i = 0; i < 17; ++i) u15[i] = a + 8'(i);
    y15 = 8'd0;
    if (s == 2'd0) u15[0] = b;
    else if (s == 2'd1) y15 = w15;
    else u15[1] = b;
    z15 = id(y15);
  end

  function automatic logic [7:0] pick4(input logic [1:0] sv, input logic [7:0] av,
                                       input logic [7:0] bv);
    case (sv)
      2'd0: return bv;
      2'd1: return av;
      2'd2: return ~bv;
      default: return bv ^ 8'h0f;
    endcase
  endfunction

  initial begin
    logic [7:0] held13;
    logic [7:0] held14;
    held13 = 8'd0;
    held14 = 8'd0;
    for (int m = 0; m < 32; ++m) begin
      a = 8'(m * 29 + 3);
      b = 8'(m * 53 + 17);
      s = 2'(m);
      e = m[2];
      f = m[3];
      #1;
      `checkh(y1, e ? a : b);
      `checkh(z1, e ? 8'(a + 8'd1) : 8'd0);
      `checkh(y2, e ? b : a);
      `checkh(z2, e ? 8'd0 : a ^ 8'h5a);
      `checkh(y3, e ? (f ? a : b) : ~b);
      `checkh(z3, (e && f) ? 8'(a - 8'd3) : 8'd0);
      `checkh(y4, pick4(s, a, b));
      `checkh(z4, s == 2'd1 ? 8'(a + 8'd4) : 8'd0);
      `checkh(y5, s == 2'd0 ? b : s == 2'd1 ? ~b : s == 2'd2 ? a : 8'(b + 8'd1));
      `checkh(z5, s == 2'd2 ? a ^ 8'hc3 : 8'd0);
      `checkh(y6, s == 2'd0 ? a : s == 2'd1 ? b : ~b);
      `checkh(z6, s == 2'd0 ? 8'(a + 8'd6) : 8'd0);
      `checkh(y7, s == 2'd0 ? b : s == 2'd1 ? a : ~b);
      `checkh(z7, s == 2'd1 ? a ^ 8'h77 : 8'd0);
      `checkh(q7, s == 2'd2 ? 8'd2 : s == 2'd3 ? 8'd1 : 8'd0);
      `checkh(u8[0], e ? a : 8'd0);
      `checkh(u8[1], e ? a : 8'd0);
      `checkh(
          z9,
          (5'(a) == 5'd0 ? b : 8'd0) ^ (5'(a) == 5'd5 ? b : 8'd5) ^ (5'(a) >= 5'd19 ? b : 8'd19));
      `checkh(y10, {7'd0, a});
      `checkh(z10, {7'd0, a} + 15'd7);
      for (int k = 0; k < 36; ++k) `checkh(z11[k], 6'(b) == 6'(k) ? 8'(a + 8'(k)) : 8'd0);
      `checkh(y11_0, (6'(b) < 6'd36 && b[0]) ? b ^ 8'(6'(b)) : a);
      `checkh(y11_1, (6'(b) < 6'd36 && !b[0]) ? b ^ 8'(6'(b)) : a);
      `checkh(q12, a);
      `checkh(y12, e ? b : a);
      `checkh(z12, e ? 8'd0 : a ^ 8'h3c);
      if (e) held13 = b;
      `checkh(q13, held13);
      `checkh(z13, held13);
      `checkh(y13, 8'(held13 + 8'd1));
      if (e) held14 = a;
      `checkh(q14, held14);
      if (!e) `checkh(z14, held14);
      `checkh(y14, 8'(held14 + 8'd2));
      begin
        logic [7:0] sum15;
        sum15 = 8'd0;
        for (int i = 0; i < 17; ++i) sum15 = sum15 + 8'(a + 8'(i));
        `checkh(z15, s == 2'd1 ? sum15 : 8'd0);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
