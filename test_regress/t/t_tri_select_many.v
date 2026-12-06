// DESCRIPTION: Verilator: Tristate net with many part select drivers
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  int cyc = 0;
  logic [64:0] crc = 65'h1_5aef_0c8d_d70a_4497;
  logic [64:0] d;
  logic [64:0] en;
  logic sel;
  always_comb begin
    d = crc;
    en = {crc[0], crc[64:1]} ^ crc;
    sel = crc[3];
  end

  // One driver per bit
  tri0 [64:0] bits;
  for (genvar i = 0; i < 65; ++i) begin : gen_bits
    assign bits[i] = en[i] ? d[i] : 1'bz;
  end

  // Drivers of overlapping selects
  wire [32:0] fields;
  for (genvar i = 0; i < 33; ++i) begin : gen_fields_bit
    assign fields[i] = sel ? d[i] : 1'bz;
  end
  for (genvar i = 0; i < 11; ++i) begin : gen_fields_field
    assign fields[i*3+:3] = sel ? 3'bz : ~d[i*3+:3];
  end

  // A chain of drivers of selects each overlapping the next
  tri0 [16:0] chain;
  for (genvar i = 0; i < 16; ++i) begin : gen_chain
    assign chain[i+:2] = en[i] ? d[i+:2] : 2'bz;
  end

  // Drivers whose enables have side effects
  tri0 [7:0] called;
  function automatic bit enable(logic x);
`ifdef VERILATOR
    void'($c("0"));
`endif
    return x;
  endfunction
  for (genvar i = 0; i < 8; ++i) begin : gen_called
    assign called[i] = enable(en[i]) ? d[i] : 1'bz;
  end

  // Drivers of the bits of a net with an ascending range, and of one with a nonzero least
  // significant bit
  // verilator lint_off ASCRANGE
  tri0 [0:7] up;
  // verilator lint_on ASCRANGE
  tri0 [10:3] off;
  for (genvar i = 0; i < 8; ++i) begin : gen_ranges
    assign up[i] = en[i] ? d[i] : 1'bz;
    assign off[i+3] = en[i] ? d[i] : 1'bz;
  end

  // Drivers of bits beside one of a select partly out of range, which does not share variables
  // and whose bits are not checked here
  tri0 [3:0] clip;
  for (genvar i = 1; i < 3; ++i) begin : gen_clip
    assign clip[i] = en[i] ? d[i] : 1'bz;
  end
  // verilator lint_off SELRANGE
  assign clip[-1+:2] = sel ? d[1:0] : 2'bz;
  // verilator lint_on SELRANGE

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[63:0], crc[64] ^ crc[2] ^ crc[0]};
    `checkh(bits, d & en);
    `checkh(fields, sel ? d[32:0] : ~d[32:0]);
    `checkh(chain, d[16:0] & ({1'b0, en[15:0]} | {en[15:0], 1'b0}));
    `checkh(called, d[7:0] & en[7:0]);
    for (int i = 0; i < 8; ++i) `checkh(up[i], d[i] & en[i]);
    `checkh(off, d[7:0] & en[7:0]);
    `checkh(clip[2:1], d[2:1] & en[2:1]);
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
