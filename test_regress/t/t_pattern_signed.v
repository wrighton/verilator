// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module osink (
    output wire [6:0] p,
    input wire [6:0] value
);
  assign p = value;
endmodule

// A packed assignment pattern has the signedness of its type (IEEE 1800-2023 10.9)
module t;
  typedef struct packed signed {
    logic [2:0] hi;
    logic [3:0] lo;
  } ss7_t;
  typedef struct packed {
    logic [2:0] hi;
    logic [3:0] lo;
  } us7_t;
  typedef logic signed [2:0][4:0] sa15_t;
  typedef logic [6:0] u7_t;
  typedef logic signed [7:0] s8_t;
  typedef s8_t [0:0] ua8_t;
  typedef logic [0:0][7:0] uu8_t;
  typedef struct packed {byte m;} ub_t;
  typedef logic signed [64:0] s65_t;
  localparam int LP = int'(byte '{7: 1'b1, default: 1'b0});

  // A signed pattern connected to an output port is driven by it
  logic [6:0] value;
  wire [2:0] oh;
  wire [3:0] ol;
  osink o (
      .p(ss7_t '{oh, ol}),
      .value(value)
  );

  initial begin
    logic one;
    logic zero;
    one = 1'($urandom_range(1, 1));
    zero = 1'($urandom_range(0, 0));
    // Basic type, negative and positive
    `checkd(int'(byte '{7: one, default: 1'b0}), -128);
    `checkd(int'(byte '{7: zero, 6: one, default: 1'b0}), 64);
    `checkd(longint'(byte '{default: one}), -1);
    `checkd(longint'(byte '{7: zero, default: one}), 127);
    `checkd(int'(shortint '{15: one, 0: one, default: 1'b0}), -32767);
    `checkd(int'(shortint '{15: zero, 0: one, default: 1'b0}), 1);
    `checkd(byte'(byte '{7: one, default: 1'b0} >>> 1), -64);
    `checkd(byte'(byte '{6: one, default: 1'b0} >>> 1), 32);
    `checkd(byte '{7: one, default: 1'b0} < byte'(0), 1'b1);
    `checkd(byte '{7: zero, default: one} < byte'(0), 1'b0);
    `checkd(int'(u7_t '{6: one, default: 1'b0}), 64);
    `checkd(LP, -128);
    `checkd(s65_t '{64: one, default: 1'b0} >>> 64, -65'sd1);
    `checkd(s65_t '{63: one, default: 1'b0} >>> 63, 65'sd1);
    // Packed structure
    `checkd(int'(ss7_t '{hi: {one, 2'b00}, lo: 4'h1}), -63);
    `checkd(int'(ss7_t '{hi: {zero, 2'b10}, lo: 4'h1}), 33);
    `checkd(int'(us7_t '{hi: {one, 2'b00}, lo: 4'h1}), 65);
    // Packed array
    `checkd(int'(sa15_t '{2: {one, 4'h0}, 1: 5'h0, 0: 5'h3}), -16381);
    `checkd(int'(sa15_t '{2: {zero, 4'h1}, 1: 5'h0, 0: 5'h3}), 1027);
    `checkd(int'(ua8_t '{s8_t '{7: one, 0: one, default: zero}}), 129);
    `checkd(int'(ua8_t '{s8_t '{7: zero, 0: one, default: zero}}), 1);
    // Unsigned, so zero-extended, of one signed element or member
    `checkd(int'(uu8_t '{s8_t '{7: one, 0: one, default: zero}}), 129);
    `checkd(int'(ub_t '{m: {one, 6'h0, one}}), 129);
    // Also as the index of a written variable, where it is not written
    begin
      byte b;
      bit [1:0] written;
      bit [255:0] d;
      b = {one, 6'h0, one};
      written = '0;
      d = '0;
      written[int'(ub_t '{m:b})<0?0 : 1] = 1'b1;
      d[int'(ub_t '{m:b})] = 1'b1;
      `checkd(written, 2'b10);
      `checkd(d[129], 1'b1);
    end
    // Case item, where only -128 matches; a guard, which also holds without the fix
    begin
      int hits;
      hits = 0;
      for (int k = -128; k < 128; ++k) begin
        // The item is extended to the width of k as it is signed
        // verilator lint_off WIDTHEXPAND
        case (k)
          byte '{7: one, default: zero} : ++hits;
          default: ;
        endcase
        // verilator lint_on WIDTHEXPAND
      end
      `checkd(hits, 1);
    end
    // Port connections
    value = 7'h41;
    #1;
    `checkd({oh, ol}, 7'h41);
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // A signed pattern as the operand of a conditional item of an unpacked array concatenation
  // is one element
  typedef int iq_t[$];
  typedef int id_t[];
  bit csel;
  bit cone;
  initial begin
    int iq[$];
    int id[];
    for (int sel = 0; sel < 2; ++sel) begin
      csel = sel != 0;
      cone = sel == 0;
      #0;
      // verilator lint_off NONSTD
      iq = {csel ? iq_t'{1, 2} : '{default: cone}};
      `checkd(iq.size(), csel ? 2 : 1);
      `checkd(iq[0], csel ? 1 : -1);
      iq = {csel ? iq_t'{1, 2} : '{0: cone, default: 1'b0}};
      `checkd(iq.size(), csel ? 2 : 1);
      `checkd(iq[0], 1);
      id = {csel ? id_t'{1, 2} : '{default: cone}};
      // verilator lint_on NONSTD
      `checkd(id.size(), csel ? 2 : 1);
      `checkd(id[0], csel ? 1 : -1);
    end
  end

  // Other operands of such an item are one element too
  initial begin
    logic sel;
    logic [1:0] v;
    int q[$];
    v = 2'b10;
    sel = 0;
    // verilator lint_off NONSTD
    // verilator lint_off WIDTHEXPAND
    q = {sel ? iq_t'{1} : $unsigned(v)};
    `checkd(q.size(), 1);
    `checkd(q[0], 2);
    q = {sel ? iq_t'{1} : $signed(v)};
    `checkd(q.size(), 1);
    `checkd(q[0], -2);
    // verilator lint_on WIDTHEXPAND
    // verilator lint_on NONSTD
  end
endmodule
