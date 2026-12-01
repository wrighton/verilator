// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The members of many objects a constraint of their holder reads are spread in one solve.
// Their constraints against constants narrow the values spreading ties them to, so a check
// is made only for each conflicting term, here one per object: else the members fixed or
// in a range would cost checks enough to run out of them before any of the terms is spread.

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);

class Sub;
  rand bit [15:0] h;
  rand bit [15:0] r;
  rand bit [15:0] s;
  rand bit [15:0] a;
  rand bit [15:0] b;
  rand bit [15:0] v;
  rand bit [7:0] arr[4];
  rand bit [7:0] fx[2];
  constraint c {
    h == 16'd77;
    r < 16'd300;
    soft s == 16'h55;
    b == a + 16'd1;
    foreach (arr[i]) arr[i] < 8'd40;
    foreach (fx[i]) fx[i] == 8'd3;
  }
endclass

class Top;
  rand Sub u0, u1, u2, u3, u4, u5, u6, u7;
  rand Sub u8, u9, u10, u11, u12, u13, u14, u15;
  rand Sub u16, u17, u18, u19, u20, u21, u22, u23;
  rand Sub u24, u25, u26, u27, u28, u29, u30, u31;
  rand Sub u32, u33, u34, u35, u36, u37, u38, u39;
  rand Sub u40, u41, u42, u43, u44, u45, u46, u47;
  Sub all[$];
  constraint c_v {
    u0.v != 16'd0; u1.v != 16'd1; u2.v != 16'd2; u3.v != 16'd3; u4.v != 16'd4;
    u5.v != 16'd5; u6.v != 16'd6; u7.v != 16'd7; u8.v != 16'd8; u9.v != 16'd9;
    u10.v != 16'd10; u11.v != 16'd11; u12.v != 16'd12; u13.v != 16'd13; u14.v != 16'd14;
    u15.v != 16'd15; u16.v != 16'd16; u17.v != 16'd17; u18.v != 16'd18; u19.v != 16'd19;
    u20.v != 16'd20; u21.v != 16'd21; u22.v != 16'd22; u23.v != 16'd23; u24.v != 16'd24;
    u25.v != 16'd25; u26.v != 16'd26; u27.v != 16'd27; u28.v != 16'd28; u29.v != 16'd29;
    u30.v != 16'd30; u31.v != 16'd31; u32.v != 16'd32; u33.v != 16'd33; u34.v != 16'd34;
    u35.v != 16'd35; u36.v != 16'd36; u37.v != 16'd37; u38.v != 16'd38; u39.v != 16'd39;
    u40.v != 16'd40; u41.v != 16'd41; u42.v != 16'd42; u43.v != 16'd43; u44.v != 16'd44;
    u45.v != 16'd45; u46.v != 16'd46; u47.v != 16'd47;
  }
  function new();
    u0 = new; u1 = new; u2 = new; u3 = new; u4 = new; u5 = new;
    u6 = new; u7 = new; u8 = new; u9 = new; u10 = new; u11 = new;
    u12 = new; u13 = new; u14 = new; u15 = new; u16 = new; u17 = new;
    u18 = new; u19 = new; u20 = new; u21 = new; u22 = new; u23 = new;
    u24 = new; u25 = new; u26 = new; u27 = new; u28 = new; u29 = new;
    u30 = new; u31 = new; u32 = new; u33 = new; u34 = new; u35 = new;
    u36 = new; u37 = new; u38 = new; u39 = new; u40 = new; u41 = new;
    u42 = new; u43 = new; u44 = new; u45 = new; u46 = new; u47 = new;
    all = {
      u0, u1, u2, u3, u4, u5, u6, u7, u8, u9, u10, u11,
      u12, u13, u14, u15, u16, u17, u18, u19, u20, u21, u22, u23,
      u24, u25, u26, u27, u28, u29, u30, u31, u32, u33, u34, u35,
      u36, u37, u38, u39, u40, u41, u42, u43, u44, u45, u46, u47
    };
  endfunction
endclass

// Many elements of an array of the class, each within a range, solved as a whole
class Big;
  rand int big[100];
  constraint c_big {foreach (big[i]) big[i] inside {[0 : 999]};}
  constraint c_ends {big[0] != big[99];}
endclass

module t;
  localparam int CALLS = 4;
  initial begin
    automatic Top o = new;
    bit [15:0] rs[48][$];
    bit [7:0] arrs[48][$];
    int ok;
    int spreadR;
    int spreadArr;
    for (int call = 0; call < CALLS; ++call) begin
      ok = o.randomize();
      `checkd(ok, 1);
      foreach (o.all[i]) begin
        `checkd(o.all[i].h, 16'd77);
        if (o.all[i].r >= 16'd300) `stop;
        `checkd(o.all[i].s, 16'h55);
        `checkd(o.all[i].b, o.all[i].a + 16'd1);
        if (o.all[i].v == 16'(i)) `stop;
        foreach (o.all[i].arr[j]) if (o.all[i].arr[j] >= 8'd40) `stop;
        foreach (o.all[i].fx[j]) `checkd(o.all[i].fx[j], 8'd3);
        rs[i].push_back(o.all[i].r);
        arrs[i].push_back(o.all[i].arr[1]);
      end
    end
    // Spread: the members in a range take different values from call to call
    spreadR = 0;
    spreadArr = 0;
    for (int i = 0; i < 48; ++i) begin
      if (rs[i].unique().size() > 1) ++spreadR;
      if (arrs[i].unique().size() > 1) ++spreadArr;
    end
    `check_range(spreadR, 48 * 3 / 4, 48);
    `check_range(spreadArr, 48 * 3 / 4, 48);
    // The elements of a large array of the class, each tied to a value in its range
    begin
      automatic Big big = new;
      repeat (3) begin
        ok = big.randomize();
        `checkd(ok, 1);
        foreach (big.big[i]) `check_range(big.big[i], 0, 999);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
