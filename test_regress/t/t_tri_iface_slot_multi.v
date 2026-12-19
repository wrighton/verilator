// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets of modules instantiated on several of a few interface
// instances, each instance of a module on another, so a driver writes several interface
// instances, and shares a slot only where none of them is written by another driver of it; each
// net driven by drivers that do not conflict, as random drivers come and go, has their value, and
// each undriven tri1 net is 1
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  tri w;
  tri1 w1;
endinterface
module M0 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule
module M1 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w1 = e ? v : 1'bz;
endmodule
module M2 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule
module M3 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule
module M4 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule
module M5 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule
module M6 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w1 = e ? v : 1'bz;
endmodule
module M7 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w1 = e ? v : 1'bz;
endmodule
module M8 (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w1 = e ? v : 1'bz;
endmodule
module t;
  logic [43:0] sig = 0;
  logic [63:0] lfsr = 64'he14f0d18c1f016b1;
  ifc u0 ();
  ifc u1 ();
  ifc u2 ();
  ifc u3 ();
  ifc u4 ();
  M0 m0_2 (
      .p(u2),
      .e(sig[0]),
      .v(sig[1])
  );
  M0 m0_0 (
      .p(u0),
      .e(sig[2]),
      .v(sig[3])
  );
  M0 m0_4 (
      .p(u4),
      .e(sig[4]),
      .v(sig[5])
  );
  M1 m1_3 (
      .p(u3),
      .e(sig[6]),
      .v(sig[7])
  );
  M1 m1_4 (
      .p(u4),
      .e(sig[8]),
      .v(sig[9])
  );
  M2 m2_3 (
      .p(u3),
      .e(sig[10]),
      .v(sig[11])
  );
  M2 m2_1 (
      .p(u1),
      .e(sig[12]),
      .v(sig[13])
  );
  M3 m3_1 (
      .p(u1),
      .e(sig[14]),
      .v(sig[15])
  );
  M3 m3_0 (
      .p(u0),
      .e(sig[16]),
      .v(sig[17])
  );
  M4 m4_3 (
      .p(u3),
      .e(sig[18]),
      .v(sig[19])
  );
  M4 m4_1 (
      .p(u1),
      .e(sig[20]),
      .v(sig[21])
  );
  M4 m4_2 (
      .p(u2),
      .e(sig[22]),
      .v(sig[23])
  );
  M5 m5_1 (
      .p(u1),
      .e(sig[24]),
      .v(sig[25])
  );
  M5 m5_3 (
      .p(u3),
      .e(sig[26]),
      .v(sig[27])
  );
  M6 m6_4 (
      .p(u4),
      .e(sig[28]),
      .v(sig[29])
  );
  M6 m6_2 (
      .p(u2),
      .e(sig[30]),
      .v(sig[31])
  );
  M6 m6_3 (
      .p(u3),
      .e(sig[32]),
      .v(sig[33])
  );
  M7 m7_1 (
      .p(u1),
      .e(sig[34]),
      .v(sig[35])
  );
  M7 m7_0 (
      .p(u0),
      .e(sig[36]),
      .v(sig[37])
  );
  M7 m7_2 (
      .p(u2),
      .e(sig[38]),
      .v(sig[39])
  );
  M8 m8_3 (
      .p(u3),
      .e(sig[40]),
      .v(sig[41])
  );
  M8 m8_1 (
      .p(u1),
      .e(sig[42]),
      .v(sig[43])
  );
  int n_en;
  bit conflict;
  logic val;
  int checked = 0;
  initial begin
    for (int c = 0; c < 300; ++c) begin
      for (int i = 0; i < 44; ++i) begin
        lfsr = {lfsr[62:0], lfsr[63] ^ lfsr[62] ^ lfsr[60] ^ lfsr[59]};
        sig[i] = (i % 2 == 1) ? lfsr[0] : (lfsr[0] & lfsr[3] & lfsr[7]);
      end
      #1;
      // u0.w: 2 drivers
      n_en = 0;
      conflict = 0;
      if (sig[2]) begin
        if (n_en != 0 && val !== sig[3]) conflict = 1;
        val = sig[3];
        ++n_en;
      end
      if (sig[16]) begin
        if (n_en != 0 && val !== sig[17]) conflict = 1;
        val = sig[17];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u0.w, val);
        ++checked;
      end
      // u0.w1: 1 drivers
      n_en = 0;
      conflict = 0;
      if (sig[36]) begin
        if (n_en != 0 && val !== sig[37]) conflict = 1;
        val = sig[37];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u0.w1, val);
        ++checked;
      end
      else if (n_en == 0) begin
        // Pulled up when undriven
        `checkh(u0.w1, 1'b1);
      end
      // u1.w: 4 drivers
      n_en = 0;
      conflict = 0;
      if (sig[12]) begin
        if (n_en != 0 && val !== sig[13]) conflict = 1;
        val = sig[13];
        ++n_en;
      end
      if (sig[14]) begin
        if (n_en != 0 && val !== sig[15]) conflict = 1;
        val = sig[15];
        ++n_en;
      end
      if (sig[20]) begin
        if (n_en != 0 && val !== sig[21]) conflict = 1;
        val = sig[21];
        ++n_en;
      end
      if (sig[24]) begin
        if (n_en != 0 && val !== sig[25]) conflict = 1;
        val = sig[25];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u1.w, val);
        ++checked;
      end
      // u1.w1: 2 drivers
      n_en = 0;
      conflict = 0;
      if (sig[34]) begin
        if (n_en != 0 && val !== sig[35]) conflict = 1;
        val = sig[35];
        ++n_en;
      end
      if (sig[42]) begin
        if (n_en != 0 && val !== sig[43]) conflict = 1;
        val = sig[43];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u1.w1, val);
        ++checked;
      end
      else if (n_en == 0) begin
        // Pulled up when undriven
        `checkh(u1.w1, 1'b1);
      end
      // u2.w: 2 drivers
      n_en = 0;
      conflict = 0;
      if (sig[0]) begin
        if (n_en != 0 && val !== sig[1]) conflict = 1;
        val = sig[1];
        ++n_en;
      end
      if (sig[22]) begin
        if (n_en != 0 && val !== sig[23]) conflict = 1;
        val = sig[23];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u2.w, val);
        ++checked;
      end
      // u2.w1: 2 drivers
      n_en = 0;
      conflict = 0;
      if (sig[30]) begin
        if (n_en != 0 && val !== sig[31]) conflict = 1;
        val = sig[31];
        ++n_en;
      end
      if (sig[38]) begin
        if (n_en != 0 && val !== sig[39]) conflict = 1;
        val = sig[39];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u2.w1, val);
        ++checked;
      end
      else if (n_en == 0) begin
        // Pulled up when undriven
        `checkh(u2.w1, 1'b1);
      end
      // u3.w: 3 drivers
      n_en = 0;
      conflict = 0;
      if (sig[10]) begin
        if (n_en != 0 && val !== sig[11]) conflict = 1;
        val = sig[11];
        ++n_en;
      end
      if (sig[18]) begin
        if (n_en != 0 && val !== sig[19]) conflict = 1;
        val = sig[19];
        ++n_en;
      end
      if (sig[26]) begin
        if (n_en != 0 && val !== sig[27]) conflict = 1;
        val = sig[27];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u3.w, val);
        ++checked;
      end
      // u3.w1: 3 drivers
      n_en = 0;
      conflict = 0;
      if (sig[6]) begin
        if (n_en != 0 && val !== sig[7]) conflict = 1;
        val = sig[7];
        ++n_en;
      end
      if (sig[32]) begin
        if (n_en != 0 && val !== sig[33]) conflict = 1;
        val = sig[33];
        ++n_en;
      end
      if (sig[40]) begin
        if (n_en != 0 && val !== sig[41]) conflict = 1;
        val = sig[41];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u3.w1, val);
        ++checked;
      end
      else if (n_en == 0) begin
        // Pulled up when undriven
        `checkh(u3.w1, 1'b1);
      end
      // u4.w: 1 drivers
      n_en = 0;
      conflict = 0;
      if (sig[4]) begin
        if (n_en != 0 && val !== sig[5]) conflict = 1;
        val = sig[5];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u4.w, val);
        ++checked;
      end
      // u4.w1: 2 drivers
      n_en = 0;
      conflict = 0;
      if (sig[8]) begin
        if (n_en != 0 && val !== sig[9]) conflict = 1;
        val = sig[9];
        ++n_en;
      end
      if (sig[28]) begin
        if (n_en != 0 && val !== sig[29]) conflict = 1;
        val = sig[29];
        ++n_en;
      end
      if (n_en != 0 && !conflict) begin
        `checkh(u4.w1, val);
        ++checked;
      end
      else if (n_en == 0) begin
        // Pulled up when undriven
        `checkh(u4.w1, 1'b1);
      end
    end
    // Most cycles drive some nets without conflict
    if (checked < 300) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
