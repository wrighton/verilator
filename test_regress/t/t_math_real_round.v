// DESCRIPTION: Verilator: Verilog Test module
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2011 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

// verilog_format: off
`define is_near_real(a,b)  (( ((a)<(b)) ? (b)-(a) : (a)-(b)) < (((a)/(b))*0.0001))
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc;

  real r;
  reg [31:0] v32;
  reg [63:0] v64;
  reg [95:0] v96;
  reg [64:0] v65;
  reg [99:0] v100;
  reg [159:0] v160;

  initial begin
    // verilator lint_off REALCVT
    v32 = -1.5;
    v64 = -1.5;
    v96 = -1.5;
    // verilator lint_on REALCVT
    `checkh(v32, 32'hfffffffe);
    `checkh(v64, 64'hfffffffffffffffe);
    `checkh(v96, 96'hfffffffffffffffffffffffe);

    // verilator lint_off REALCVT
    v32 = 12456789012345678912345.5;
    v64 = 12456789012345678912345.5;
    v96 = 12456789012345678912345.5;
    // verilator lint_on REALCVT
    `checkh(v32, 32'he5400000);
    `checkh(v64, 64'h48acb7d4e5400000);
    `checkh(v96, 96'h000002a348acb7d4e5400000);

    // verilator lint_off REALCVT
    v32 = -12456789012345678912345.5;
    v64 = -12456789012345678912345.5;
    v96 = -12456789012345678912345.5;
    // verilator lint_on REALCVT
    `checkh(v32, 32'h1ac00000);
    `checkh(v64, 64'hb753482b1ac00000);
    `checkh(v96, 96'hfffffd5cb753482b1ac00000);
  end

  // Test loop
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 10) begin
      r <= 0;
    end
    else if (cyc == 11) begin
      // verilator lint_off REALCVT
      v32 = r;
      v64 = r;
      v96 = r;
      // verilator lint_on REALCVT
      `checkh(v32, '0);
      `checkh(v64, '0);
      `checkh(v96, '0);
    end
    else if (cyc == 20) begin
      r <= -5.24567;
    end
    else if (cyc == 21) begin
      // verilator lint_off REALCVT
      v32 = r;
      v64 = r;
      v96 = r;
      // verilator lint_on REALCVT
      `checkh(v32, 32'hfffffffb);
      `checkh(v64, 64'hfffffffffffffffb);
      `checkh(v96, 96'hfffffffffffffffffffffffb);
    end
    else if (cyc == 30) begin
      r <= 12456789012345678912345.5;
    end
    else if (cyc == 31) begin
      // verilator lint_off REALCVT
      v32 = r;
      v64 = r;
      v96 = r;
      // verilator lint_on REALCVT
      `checkh(v32, 32'he5400000);
      `checkh(v64, 64'h48acb7d4e5400000);
      `checkh(v96, 96'h000002a348acb7d4e5400000);
    end
    else if (cyc == 40) begin
      // The real needs more bits than some targets have, whose upper bits are lost
      r <= 2.0 ** 97 + 2.0 ** 60;
    end
    else if (cyc == 41) begin
      // verilator lint_off REALCVT
      v65 = r;
      v96 = r;
      v100 = r;
      v160 = r;
      // verilator lint_on REALCVT
      `checkh(v65, 65'h1 << 60);
      `checkh(v96, 96'h1 << 60);
      `checkh(v100, (100'h1 << 97) + (100'h1 << 60));
      `checkh(v160, (160'h1 << 97) + (160'h1 << 60));
    end
    else if (cyc == 50) begin
      r <= -(2.0 ** 97 + 2.0 ** 60);
    end
    else if (cyc == 51) begin
      // verilator lint_off REALCVT
      v65 = r;
      v96 = r;
      v100 = r;
      v160 = r;
      // verilator lint_on REALCVT
      `checkh(v65, -(65'h1 << 60));
      `checkh(v96, -(96'h1 << 60));
      `checkh(v100, -((100'h1 << 97) + (100'h1 << 60)));
      `checkh(v160, -((160'h1 << 97) + (160'h1 << 60)));
    end
    else if (cyc == 60) begin
      r <= 2.0 ** 115 + 2.0 ** 64;
    end
    else if (cyc == 61) begin
      // verilator lint_off REALCVT
      v65 = r;
      v96 = r;
      v100 = r;
      v160 = r;
      // verilator lint_on REALCVT
      `checkh(v65, 65'h1 << 64);
      `checkh(v96, 96'h1 << 64);
      `checkh(v100, 100'h1 << 64);
      `checkh(v160, (160'h1 << 115) + (160'h1 << 64));
    end
    else if (cyc == 70) begin
      r <= 2.0 ** 140 + 2.0 ** 90;
    end
    else if (cyc == 71) begin
      // verilator lint_off REALCVT
      v65 = r;
      v96 = r;
      v100 = r;
      v160 = r;
      // verilator lint_on REALCVT
      `checkh(v65, 65'h0);
      `checkh(v96, 96'h1 << 90);
      `checkh(v100, 100'h1 << 90);
      `checkh(v160, (160'h1 << 140) + (160'h1 << 90));
    end
    else if (cyc == 80) begin
      r <= 2.0 ** 117 + 2.0 ** 65;
    end
    else if (cyc == 81) begin
      // verilator lint_off REALCVT
      v65 = r;
      v96 = r;
      v100 = r;
      v160 = r;
      // verilator lint_on REALCVT
      `checkh(v65, 65'h0);
      `checkh(v96, 96'h1 << 65);
      `checkh(v100, 100'h1 << 65);
      `checkh(v160, (160'h1 << 117) + (160'h1 << 65));
    end
    else if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
