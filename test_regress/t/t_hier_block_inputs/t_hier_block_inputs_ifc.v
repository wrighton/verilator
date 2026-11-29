// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface tbi_ifc;
  logic [7:0] v;
endinterface

module tbi_ifc_read (
    tbi_ifc ifc,
    output logic [7:0] o
);
  assign o = ifc.v;
endmodule
