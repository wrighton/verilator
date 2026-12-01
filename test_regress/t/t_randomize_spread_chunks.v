// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// Objects whose members conflict with random values too often to spread them all in one go
class Sub;
  rand bit [15:0] h, r, s0, s1, s2, s3, a, b, v;
  rand bit [7:0] arr[4];
  rand bit [7:0] fx[2];
  constraint c {
    h == 16'd77;
    r < 16'd300;
    soft s0 == 16'h55;
    soft s1 == 16'h66;
    soft s2 == 16'h77;
    soft s3 == 16'h88;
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
  rand Sub u48, u49, u50, u51, u52, u53, u54, u55;
  rand Sub u56, u57, u58, u59, u60, u61, u62, u63;
  rand Sub u64, u65, u66, u67, u68, u69, u70, u71;
  rand Sub u72, u73, u74, u75, u76, u77, u78, u79;
  rand Sub u80, u81, u82, u83, u84, u85, u86, u87;
  rand Sub u88, u89, u90, u91, u92, u93, u94, u95;
  rand Sub u96, u97, u98, u99, u100, u101, u102, u103;
  rand Sub u104, u105, u106, u107, u108, u109, u110, u111;
  rand Sub u112, u113, u114, u115, u116, u117, u118, u119;
  rand Sub u120, u121, u122, u123, u124, u125, u126, u127;
  constraint c_v {
    u0.v != 16'd0; u1.v != 16'd1; u2.v != 16'd2; u3.v != 16'd3;
    u4.v != 16'd4; u5.v != 16'd5; u6.v != 16'd6; u7.v != 16'd7;
    u8.v != 16'd8; u9.v != 16'd9; u10.v != 16'd10; u11.v != 16'd11;
    u12.v != 16'd12; u13.v != 16'd13; u14.v != 16'd14; u15.v != 16'd15;
    u16.v != 16'd16; u17.v != 16'd17; u18.v != 16'd18; u19.v != 16'd19;
    u20.v != 16'd20; u21.v != 16'd21; u22.v != 16'd22; u23.v != 16'd23;
    u24.v != 16'd24; u25.v != 16'd25; u26.v != 16'd26; u27.v != 16'd27;
    u28.v != 16'd28; u29.v != 16'd29; u30.v != 16'd30; u31.v != 16'd31;
    u32.v != 16'd32; u33.v != 16'd33; u34.v != 16'd34; u35.v != 16'd35;
    u36.v != 16'd36; u37.v != 16'd37; u38.v != 16'd38; u39.v != 16'd39;
    u40.v != 16'd40; u41.v != 16'd41; u42.v != 16'd42; u43.v != 16'd43;
    u44.v != 16'd44; u45.v != 16'd45; u46.v != 16'd46; u47.v != 16'd47;
    u48.v != 16'd48; u49.v != 16'd49; u50.v != 16'd50; u51.v != 16'd51;
    u52.v != 16'd52; u53.v != 16'd53; u54.v != 16'd54; u55.v != 16'd55;
    u56.v != 16'd56; u57.v != 16'd57; u58.v != 16'd58; u59.v != 16'd59;
    u60.v != 16'd60; u61.v != 16'd61; u62.v != 16'd62; u63.v != 16'd63;
    u64.v != 16'd64; u65.v != 16'd65; u66.v != 16'd66; u67.v != 16'd67;
    u68.v != 16'd68; u69.v != 16'd69; u70.v != 16'd70; u71.v != 16'd71;
    u72.v != 16'd72; u73.v != 16'd73; u74.v != 16'd74; u75.v != 16'd75;
    u76.v != 16'd76; u77.v != 16'd77; u78.v != 16'd78; u79.v != 16'd79;
    u80.v != 16'd80; u81.v != 16'd81; u82.v != 16'd82; u83.v != 16'd83;
    u84.v != 16'd84; u85.v != 16'd85; u86.v != 16'd86; u87.v != 16'd87;
    u88.v != 16'd88; u89.v != 16'd89; u90.v != 16'd90; u91.v != 16'd91;
    u92.v != 16'd92; u93.v != 16'd93; u94.v != 16'd94; u95.v != 16'd95;
    u96.v != 16'd96; u97.v != 16'd97; u98.v != 16'd98; u99.v != 16'd99;
    u100.v != 16'd100; u101.v != 16'd101; u102.v != 16'd102; u103.v != 16'd103;
    u104.v != 16'd104; u105.v != 16'd105; u106.v != 16'd106; u107.v != 16'd107;
    u108.v != 16'd108; u109.v != 16'd109; u110.v != 16'd110; u111.v != 16'd111;
    u112.v != 16'd112; u113.v != 16'd113; u114.v != 16'd114; u115.v != 16'd115;
    u116.v != 16'd116; u117.v != 16'd117; u118.v != 16'd118; u119.v != 16'd119;
    u120.v != 16'd120; u121.v != 16'd121; u122.v != 16'd122; u123.v != 16'd123;
    u124.v != 16'd124; u125.v != 16'd125; u126.v != 16'd126; u127.v != 16'd127;
  }
  function new;
    u0 = new; u1 = new; u2 = new; u3 = new; u4 = new; u5 = new; u6 = new; u7 = new;
    u8 = new; u9 = new; u10 = new; u11 = new; u12 = new; u13 = new; u14 = new; u15 = new;
    u16 = new; u17 = new; u18 = new; u19 = new; u20 = new; u21 = new; u22 = new; u23 = new;
    u24 = new; u25 = new; u26 = new; u27 = new; u28 = new; u29 = new; u30 = new; u31 = new;
    u32 = new; u33 = new; u34 = new; u35 = new; u36 = new; u37 = new; u38 = new; u39 = new;
    u40 = new; u41 = new; u42 = new; u43 = new; u44 = new; u45 = new; u46 = new; u47 = new;
    u48 = new; u49 = new; u50 = new; u51 = new; u52 = new; u53 = new; u54 = new; u55 = new;
    u56 = new; u57 = new; u58 = new; u59 = new; u60 = new; u61 = new; u62 = new; u63 = new;
    u64 = new; u65 = new; u66 = new; u67 = new; u68 = new; u69 = new; u70 = new; u71 = new;
    u72 = new; u73 = new; u74 = new; u75 = new; u76 = new; u77 = new; u78 = new; u79 = new;
    u80 = new; u81 = new; u82 = new; u83 = new; u84 = new; u85 = new; u86 = new; u87 = new;
    u88 = new; u89 = new; u90 = new; u91 = new; u92 = new; u93 = new; u94 = new; u95 = new;
    u96 = new; u97 = new; u98 = new; u99 = new; u100 = new; u101 = new; u102 = new; u103 = new;
    u104 = new; u105 = new; u106 = new; u107 = new; u108 = new; u109 = new; u110 = new; u111 = new;
    u112 = new; u113 = new; u114 = new; u115 = new; u116 = new; u117 = new; u118 = new; u119 = new;
    u120 = new; u121 = new; u122 = new; u123 = new; u124 = new; u125 = new; u126 = new; u127 = new;
  endfunction
endclass

module t;
  initial begin
    bit [15:0] vs[128][$];
    int spread;
    repeat (3) begin
      automatic Top o = new;
      automatic int ok = o.randomize();
      `checkd(ok, 1);
      vs[0].push_back(o.u0.v);
      vs[1].push_back(o.u1.v);
      vs[2].push_back(o.u2.v);
      vs[3].push_back(o.u3.v);
      vs[4].push_back(o.u4.v);
      vs[5].push_back(o.u5.v);
      vs[6].push_back(o.u6.v);
      vs[7].push_back(o.u7.v);
      vs[8].push_back(o.u8.v);
      vs[9].push_back(o.u9.v);
      vs[10].push_back(o.u10.v);
      vs[11].push_back(o.u11.v);
      vs[12].push_back(o.u12.v);
      vs[13].push_back(o.u13.v);
      vs[14].push_back(o.u14.v);
      vs[15].push_back(o.u15.v);
      vs[16].push_back(o.u16.v);
      vs[17].push_back(o.u17.v);
      vs[18].push_back(o.u18.v);
      vs[19].push_back(o.u19.v);
      vs[20].push_back(o.u20.v);
      vs[21].push_back(o.u21.v);
      vs[22].push_back(o.u22.v);
      vs[23].push_back(o.u23.v);
      vs[24].push_back(o.u24.v);
      vs[25].push_back(o.u25.v);
      vs[26].push_back(o.u26.v);
      vs[27].push_back(o.u27.v);
      vs[28].push_back(o.u28.v);
      vs[29].push_back(o.u29.v);
      vs[30].push_back(o.u30.v);
      vs[31].push_back(o.u31.v);
      vs[32].push_back(o.u32.v);
      vs[33].push_back(o.u33.v);
      vs[34].push_back(o.u34.v);
      vs[35].push_back(o.u35.v);
      vs[36].push_back(o.u36.v);
      vs[37].push_back(o.u37.v);
      vs[38].push_back(o.u38.v);
      vs[39].push_back(o.u39.v);
      vs[40].push_back(o.u40.v);
      vs[41].push_back(o.u41.v);
      vs[42].push_back(o.u42.v);
      vs[43].push_back(o.u43.v);
      vs[44].push_back(o.u44.v);
      vs[45].push_back(o.u45.v);
      vs[46].push_back(o.u46.v);
      vs[47].push_back(o.u47.v);
      vs[48].push_back(o.u48.v);
      vs[49].push_back(o.u49.v);
      vs[50].push_back(o.u50.v);
      vs[51].push_back(o.u51.v);
      vs[52].push_back(o.u52.v);
      vs[53].push_back(o.u53.v);
      vs[54].push_back(o.u54.v);
      vs[55].push_back(o.u55.v);
      vs[56].push_back(o.u56.v);
      vs[57].push_back(o.u57.v);
      vs[58].push_back(o.u58.v);
      vs[59].push_back(o.u59.v);
      vs[60].push_back(o.u60.v);
      vs[61].push_back(o.u61.v);
      vs[62].push_back(o.u62.v);
      vs[63].push_back(o.u63.v);
      vs[64].push_back(o.u64.v);
      vs[65].push_back(o.u65.v);
      vs[66].push_back(o.u66.v);
      vs[67].push_back(o.u67.v);
      vs[68].push_back(o.u68.v);
      vs[69].push_back(o.u69.v);
      vs[70].push_back(o.u70.v);
      vs[71].push_back(o.u71.v);
      vs[72].push_back(o.u72.v);
      vs[73].push_back(o.u73.v);
      vs[74].push_back(o.u74.v);
      vs[75].push_back(o.u75.v);
      vs[76].push_back(o.u76.v);
      vs[77].push_back(o.u77.v);
      vs[78].push_back(o.u78.v);
      vs[79].push_back(o.u79.v);
      vs[80].push_back(o.u80.v);
      vs[81].push_back(o.u81.v);
      vs[82].push_back(o.u82.v);
      vs[83].push_back(o.u83.v);
      vs[84].push_back(o.u84.v);
      vs[85].push_back(o.u85.v);
      vs[86].push_back(o.u86.v);
      vs[87].push_back(o.u87.v);
      vs[88].push_back(o.u88.v);
      vs[89].push_back(o.u89.v);
      vs[90].push_back(o.u90.v);
      vs[91].push_back(o.u91.v);
      vs[92].push_back(o.u92.v);
      vs[93].push_back(o.u93.v);
      vs[94].push_back(o.u94.v);
      vs[95].push_back(o.u95.v);
      vs[96].push_back(o.u96.v);
      vs[97].push_back(o.u97.v);
      vs[98].push_back(o.u98.v);
      vs[99].push_back(o.u99.v);
      vs[100].push_back(o.u100.v);
      vs[101].push_back(o.u101.v);
      vs[102].push_back(o.u102.v);
      vs[103].push_back(o.u103.v);
      vs[104].push_back(o.u104.v);
      vs[105].push_back(o.u105.v);
      vs[106].push_back(o.u106.v);
      vs[107].push_back(o.u107.v);
      vs[108].push_back(o.u108.v);
      vs[109].push_back(o.u109.v);
      vs[110].push_back(o.u110.v);
      vs[111].push_back(o.u111.v);
      vs[112].push_back(o.u112.v);
      vs[113].push_back(o.u113.v);
      vs[114].push_back(o.u114.v);
      vs[115].push_back(o.u115.v);
      vs[116].push_back(o.u116.v);
      vs[117].push_back(o.u117.v);
      vs[118].push_back(o.u118.v);
      vs[119].push_back(o.u119.v);
      vs[120].push_back(o.u120.v);
      vs[121].push_back(o.u121.v);
      vs[122].push_back(o.u122.v);
      vs[123].push_back(o.u123.v);
      vs[124].push_back(o.u124.v);
      vs[125].push_back(o.u125.v);
      vs[126].push_back(o.u126.v);
      vs[127].push_back(o.u127.v);
    end
    // Spread in most objects, though not all fit in the checks
    spread = 0;
    foreach (vs[i]) if (vs[i].unique().size() > 1) ++spread;
    `check_range(spread, 64, 128);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
