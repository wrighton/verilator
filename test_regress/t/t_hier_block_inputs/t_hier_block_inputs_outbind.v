// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module tbi_out_drive (
    output logic [7:0] o
);
  assign o = 8'h30;
endmodule

bind tbi_out tbi_out_drive u_drive (.o(bound));
