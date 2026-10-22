// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Properties selecting from their untyped formal arguments, instanced with 16, 64
// and 256 distinct actual argument types, each type twice (IEEE 1800-2023 16.8, 16.12)

module t (
  input clk
);
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  property p16(v);
    v[0] == 1'b0;
  endproperty
  property p64(v);
    v[0] == 1'b0;
  endproperty
  property p256(v);
    v[0] == 1'b0;
  endproperty

  int fails = 0;
  for (genvar i = 1; i <= 16; ++i) begin : g16
    logic [i-1:0] v = '0;
    assert property (@(posedge clk) p16(v))
    else ++fails;
    assert property (@(posedge clk) p16(v))
    else ++fails;
  end
  for (genvar i = 1; i <= 64; ++i) begin : g64
    logic [i-1:0] v = '0;
    assert property (@(posedge clk) p64(v))
    else ++fails;
    assert property (@(posedge clk) p64(v))
    else ++fails;
  end
  for (genvar i = 1; i <= 256; ++i) begin : g256
    logic [i-1:0] v = '0;
    assert property (@(posedge clk) p256(v))
    else ++fails;
    assert property (@(posedge clk) p256(v))
    else ++fails;
  end

  final `checkd(fails, 0);
endmodule
