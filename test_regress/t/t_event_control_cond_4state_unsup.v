// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Waits on a conditional of events with a constant condition with X or Z bits, also once folded,
// and with a conditional of events with such a condition as an operand
module t;
  event ea, eb;
  localparam logic C = 1'bz;
  logic sel = 1'b1;
  initial begin
`ifdef LITERAL_Z
    @(1'bz ? ea : eb);
`elsif LITERAL_X
    @(1'bx ? ea : eb);
`elsif PARAMETER
    @(C ? ea : eb);
`elsif FOLDED
    @((1'b1 ? 1'bz : 1'b0) ? ea : eb);
`else
    @(sel ? ea : (1'bz ? ea : eb));
`endif
  end
endmodule
