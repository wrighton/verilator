// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints of member objects reading, through a non-rand class handle, objects their holder
// randomizes, deeper than its own handles, or the holder itself (IEEE 1800-2023 18.5.8)

class Item;
  rand bit [6:0] v;
  rand bit [14:0] w;
  int pre_count;
  int post_count;
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

class SibLeaf;
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [6:0] entries[];
endclass

class SibReader;
  SibLeaf leaf;
  rand bit [6:0] v;
  rand bit [6:0] w;
  constraint c {
    v == leaf.x;
    leaf.entries.size() > 0 -> w == leaf.entries[0];
  }
endclass

class SibHolder;
  rand SibLeaf leaf;
  function new;
    leaf = new;
  endfunction
endclass

class SibSplitHolder;
  rand SibLeaf leaf;
  rand Item other;
  function new;
    leaf = new;
    other = new;
  endfunction
endclass

class SibOwner;
  rand SibHolder holder;
  rand SibReader reader;
  rand SibReader readers[2];
  constraint c {holder.leaf.y == 7'd1;}
  function new;
    holder = new;
    reader = new;
    reader.leaf = holder.leaf;
    foreach (readers[i]) begin
      readers[i] = new;
      readers[i].leaf = holder.leaf;
    end
  endfunction
endclass

class SibOwnerFirst;
  rand SibReader reader;
  rand SibSplitHolder holder;
  constraint c {holder.leaf.y == 7'd1;}
  function new;
    holder = new;
    reader = new;
    reader.leaf = holder.leaf;
  endfunction
endclass

class SizeConfig;
  int n = 3;
endclass

class SibCycle;
  randc bit [1:0] c;
endclass

class SibSizedOwner;
  rand SibHolder holder;
  rand SibReader reader;
  rand SibCycle cycle;
  SizeConfig cfg;
  constraint c {
    holder.leaf.y == 7'd1;
    holder.leaf.entries.size() == cfg.n;
  }
  function new;
    cfg = new;
    cycle = new;
    holder = new;
    reader = new;
    reader.leaf = holder.leaf;
  endfunction
endclass

typedef class OwnHolder;

class OwnReader;
  OwnHolder up;
  rand bit [6:0] v;
  constraint c {v == up.z;}
endclass

class OwnHolder;
  rand bit [6:0] z;
  rand SibLeaf leaf;
  rand OwnReader reader;
  constraint c {leaf.y == 7'd1;}
  function new;
    leaf = new;
    reader = new;
    reader.up = this;
  endfunction
endclass

// The reader restricts the object it reads, which is then solved with it
class JointLeaf;
  rand bit [6:0] x;
  rand bit [6:0] y;
endclass

class JointReader;
  JointLeaf leaf;
  rand bit [6:0] v;
  constraint c {
    leaf.x < 7'd5;
    v == leaf.x + 7'd1;
  }
endclass

class JointHolder;
  rand JointLeaf leaf;
  function new;
    leaf = new;
  endfunction
endclass

class JointOwner;
  rand JointHolder hd;
  rand JointReader rd;
  bit fail;
  constraint f {fail -> hd.leaf.y == 7'd1 && hd.leaf.y == 7'd2;}
  function new;
    hd = new;
    rd = new;
    rd.leaf = hd.leaf;
  endfunction
endclass

// A reader deeper than the holder's own handles
class JointMid;
  rand JointReader rd;
  function new;
    rd = new;
  endfunction
endclass

class JointNested;
  rand JointHolder hd;
  rand JointMid mid;
  constraint k {hd.leaf.y == 7'd3;}
  function new;
    hd = new;
    mid = new;
    mid.rd.leaf = hd.leaf;
  endfunction
endclass

// Containers whose randomizer is their base class's, merging their members' constraints
typedef class DerSelf;
class DerBase;
  rand bit [3:0] q;
  constraint cq {q < 4'd9;}
endclass

class DerSelfReader;
  DerSelf up;
  rand bit [3:0] u;
  constraint cr {up != null -> u == up.z;}
endclass

class DerSelf extends DerBase;
  rand bit [3:0] z;
  rand DerSelfReader r;
  constraint cz {z inside {[1 : 9]};}
  function new;
    r = new;
    r.up = this;
  endfunction
endclass

class DerLeaf;
  rand bit [3:0] x;
  constraint cx {x inside {[3 : 13]};}
endclass

class DerLeafReader;
  DerLeaf leaf;
  rand bit [3:0] w;
  constraint cw {leaf != null -> w == leaf.x;}
endclass

class DerHolder extends DerBase;
  rand DerLeaf leaf;
  rand DerLeafReader r;
  constraint ch {q != 4'd2;}
  function new;
    leaf = new;
    r = new;
    r.leaf = leaf;
  endfunction
endclass


// More rand class handles than holderPaths() visits beyond them, before the object read
class WideCfg;
  rand bit [6:0] x;
  constraint cx {x inside {[10 : 100]};}
endclass

class WideAgent;
  WideCfg cfg;
  rand bit [6:0] v;
  constraint cv {cfg != null -> v == cfg.x;}
endclass

class Wide;
  rand WideAgent a0, a1, a2, a3, a4, a5, a6, a7, a8, a9;
  rand WideAgent a10, a11, a12, a13, a14, a15, a16, a17, a18, a19;
  rand WideAgent a20, a21, a22, a23, a24, a25, a26, a27, a28, a29;
  rand WideAgent a30, a31, a32, a33, a34, a35, a36, a37, a38, a39;
  rand WideAgent a40, a41, a42, a43, a44, a45, a46, a47, a48, a49;
  rand WideAgent a50, a51, a52, a53, a54, a55, a56, a57, a58, a59;
  rand WideAgent a60, a61, a62, a63, a64, a65, a66, a67, a68, a69;
  rand WideAgent a70, a71, a72, a73, a74, a75, a76, a77, a78, a79;
  rand WideAgent a80, a81, a82, a83, a84, a85, a86, a87, a88, a89;
  rand WideAgent a90, a91, a92, a93, a94, a95, a96, a97, a98, a99;
  rand WideAgent a100, a101, a102, a103, a104, a105, a106, a107, a108, a109;
  rand WideAgent a110, a111, a112, a113, a114, a115, a116, a117, a118, a119;
  rand WideAgent a120, a121, a122, a123, a124, a125, a126, a127, a128, a129;
  rand WideAgent a130, a131, a132, a133, a134, a135, a136, a137, a138, a139;
  rand WideAgent a140, a141, a142, a143, a144, a145, a146, a147, a148, a149;
  rand WideAgent a150, a151, a152, a153, a154, a155, a156, a157, a158, a159;
  rand WideAgent a160, a161, a162, a163, a164, a165, a166, a167, a168, a169;
  rand WideAgent a170, a171, a172, a173, a174, a175, a176, a177, a178, a179;
  rand WideAgent a180, a181, a182, a183, a184, a185, a186, a187, a188, a189;
  rand WideAgent a190, a191, a192, a193, a194, a195, a196, a197, a198, a199;
  rand WideAgent a200, a201, a202, a203, a204, a205, a206, a207, a208, a209;
  rand WideAgent a210, a211, a212, a213, a214, a215, a216, a217, a218, a219;
  rand WideAgent a220, a221, a222, a223, a224, a225, a226, a227, a228, a229;
  rand WideAgent a230, a231, a232, a233, a234, a235, a236, a237, a238, a239;
  rand WideAgent a240, a241, a242, a243, a244, a245, a246, a247, a248, a249;
  rand WideAgent a250, a251, a252, a253, a254, a255, a256, a257, a258, a259;
  rand WideCfg cfg;
  function new;
    cfg = new;
    a0 = new; a1 = new; a2 = new; a3 = new; a4 = new; a5 = new; a6 = new; a7 = new; a8 = new; a9 = new;
    a10 = new; a11 = new; a12 = new; a13 = new; a14 = new; a15 = new; a16 = new; a17 = new; a18 = new; a19 = new;
    a20 = new; a21 = new; a22 = new; a23 = new; a24 = new; a25 = new; a26 = new; a27 = new; a28 = new; a29 = new;
    a30 = new; a31 = new; a32 = new; a33 = new; a34 = new; a35 = new; a36 = new; a37 = new; a38 = new; a39 = new;
    a40 = new; a41 = new; a42 = new; a43 = new; a44 = new; a45 = new; a46 = new; a47 = new; a48 = new; a49 = new;
    a50 = new; a51 = new; a52 = new; a53 = new; a54 = new; a55 = new; a56 = new; a57 = new; a58 = new; a59 = new;
    a60 = new; a61 = new; a62 = new; a63 = new; a64 = new; a65 = new; a66 = new; a67 = new; a68 = new; a69 = new;
    a70 = new; a71 = new; a72 = new; a73 = new; a74 = new; a75 = new; a76 = new; a77 = new; a78 = new; a79 = new;
    a80 = new; a81 = new; a82 = new; a83 = new; a84 = new; a85 = new; a86 = new; a87 = new; a88 = new; a89 = new;
    a90 = new; a91 = new; a92 = new; a93 = new; a94 = new; a95 = new; a96 = new; a97 = new; a98 = new; a99 = new;
    a100 = new; a101 = new; a102 = new; a103 = new; a104 = new; a105 = new; a106 = new; a107 = new; a108 = new; a109 = new;
    a110 = new; a111 = new; a112 = new; a113 = new; a114 = new; a115 = new; a116 = new; a117 = new; a118 = new; a119 = new;
    a120 = new; a121 = new; a122 = new; a123 = new; a124 = new; a125 = new; a126 = new; a127 = new; a128 = new; a129 = new;
    a130 = new; a131 = new; a132 = new; a133 = new; a134 = new; a135 = new; a136 = new; a137 = new; a138 = new; a139 = new;
    a140 = new; a141 = new; a142 = new; a143 = new; a144 = new; a145 = new; a146 = new; a147 = new; a148 = new; a149 = new;
    a150 = new; a151 = new; a152 = new; a153 = new; a154 = new; a155 = new; a156 = new; a157 = new; a158 = new; a159 = new;
    a160 = new; a161 = new; a162 = new; a163 = new; a164 = new; a165 = new; a166 = new; a167 = new; a168 = new; a169 = new;
    a170 = new; a171 = new; a172 = new; a173 = new; a174 = new; a175 = new; a176 = new; a177 = new; a178 = new; a179 = new;
    a180 = new; a181 = new; a182 = new; a183 = new; a184 = new; a185 = new; a186 = new; a187 = new; a188 = new; a189 = new;
    a190 = new; a191 = new; a192 = new; a193 = new; a194 = new; a195 = new; a196 = new; a197 = new; a198 = new; a199 = new;
    a200 = new; a201 = new; a202 = new; a203 = new; a204 = new; a205 = new; a206 = new; a207 = new; a208 = new; a209 = new;
    a210 = new; a211 = new; a212 = new; a213 = new; a214 = new; a215 = new; a216 = new; a217 = new; a218 = new; a219 = new;
    a220 = new; a221 = new; a222 = new; a223 = new; a224 = new; a225 = new; a226 = new; a227 = new; a228 = new; a229 = new;
    a230 = new; a231 = new; a232 = new; a233 = new; a234 = new; a235 = new; a236 = new; a237 = new; a238 = new; a239 = new;
    a240 = new; a241 = new; a242 = new; a243 = new; a244 = new; a245 = new; a246 = new; a247 = new; a248 = new; a249 = new;
    a250 = new; a251 = new; a252 = new; a253 = new; a254 = new; a255 = new; a256 = new; a257 = new; a258 = new; a259 = new;
    a0.cfg = cfg; a1.cfg = cfg; a2.cfg = cfg; a3.cfg = cfg; a4.cfg = cfg; a5.cfg = cfg; a6.cfg = cfg; a7.cfg = cfg; a8.cfg = cfg; a9.cfg = cfg;
    a10.cfg = cfg; a11.cfg = cfg; a12.cfg = cfg; a13.cfg = cfg; a14.cfg = cfg; a15.cfg = cfg; a16.cfg = cfg; a17.cfg = cfg; a18.cfg = cfg; a19.cfg = cfg;
    a20.cfg = cfg; a21.cfg = cfg; a22.cfg = cfg; a23.cfg = cfg; a24.cfg = cfg; a25.cfg = cfg; a26.cfg = cfg; a27.cfg = cfg; a28.cfg = cfg; a29.cfg = cfg;
    a30.cfg = cfg; a31.cfg = cfg; a32.cfg = cfg; a33.cfg = cfg; a34.cfg = cfg; a35.cfg = cfg; a36.cfg = cfg; a37.cfg = cfg; a38.cfg = cfg; a39.cfg = cfg;
    a40.cfg = cfg; a41.cfg = cfg; a42.cfg = cfg; a43.cfg = cfg; a44.cfg = cfg; a45.cfg = cfg; a46.cfg = cfg; a47.cfg = cfg; a48.cfg = cfg; a49.cfg = cfg;
    a50.cfg = cfg; a51.cfg = cfg; a52.cfg = cfg; a53.cfg = cfg; a54.cfg = cfg; a55.cfg = cfg; a56.cfg = cfg; a57.cfg = cfg; a58.cfg = cfg; a59.cfg = cfg;
    a60.cfg = cfg; a61.cfg = cfg; a62.cfg = cfg; a63.cfg = cfg; a64.cfg = cfg; a65.cfg = cfg; a66.cfg = cfg; a67.cfg = cfg; a68.cfg = cfg; a69.cfg = cfg;
    a70.cfg = cfg; a71.cfg = cfg; a72.cfg = cfg; a73.cfg = cfg; a74.cfg = cfg; a75.cfg = cfg; a76.cfg = cfg; a77.cfg = cfg; a78.cfg = cfg; a79.cfg = cfg;
    a80.cfg = cfg; a81.cfg = cfg; a82.cfg = cfg; a83.cfg = cfg; a84.cfg = cfg; a85.cfg = cfg; a86.cfg = cfg; a87.cfg = cfg; a88.cfg = cfg; a89.cfg = cfg;
    a90.cfg = cfg; a91.cfg = cfg; a92.cfg = cfg; a93.cfg = cfg; a94.cfg = cfg; a95.cfg = cfg; a96.cfg = cfg; a97.cfg = cfg; a98.cfg = cfg; a99.cfg = cfg;
    a100.cfg = cfg; a101.cfg = cfg; a102.cfg = cfg; a103.cfg = cfg; a104.cfg = cfg; a105.cfg = cfg; a106.cfg = cfg; a107.cfg = cfg; a108.cfg = cfg; a109.cfg = cfg;
    a110.cfg = cfg; a111.cfg = cfg; a112.cfg = cfg; a113.cfg = cfg; a114.cfg = cfg; a115.cfg = cfg; a116.cfg = cfg; a117.cfg = cfg; a118.cfg = cfg; a119.cfg = cfg;
    a120.cfg = cfg; a121.cfg = cfg; a122.cfg = cfg; a123.cfg = cfg; a124.cfg = cfg; a125.cfg = cfg; a126.cfg = cfg; a127.cfg = cfg; a128.cfg = cfg; a129.cfg = cfg;
    a130.cfg = cfg; a131.cfg = cfg; a132.cfg = cfg; a133.cfg = cfg; a134.cfg = cfg; a135.cfg = cfg; a136.cfg = cfg; a137.cfg = cfg; a138.cfg = cfg; a139.cfg = cfg;
    a140.cfg = cfg; a141.cfg = cfg; a142.cfg = cfg; a143.cfg = cfg; a144.cfg = cfg; a145.cfg = cfg; a146.cfg = cfg; a147.cfg = cfg; a148.cfg = cfg; a149.cfg = cfg;
    a150.cfg = cfg; a151.cfg = cfg; a152.cfg = cfg; a153.cfg = cfg; a154.cfg = cfg; a155.cfg = cfg; a156.cfg = cfg; a157.cfg = cfg; a158.cfg = cfg; a159.cfg = cfg;
    a160.cfg = cfg; a161.cfg = cfg; a162.cfg = cfg; a163.cfg = cfg; a164.cfg = cfg; a165.cfg = cfg; a166.cfg = cfg; a167.cfg = cfg; a168.cfg = cfg; a169.cfg = cfg;
    a170.cfg = cfg; a171.cfg = cfg; a172.cfg = cfg; a173.cfg = cfg; a174.cfg = cfg; a175.cfg = cfg; a176.cfg = cfg; a177.cfg = cfg; a178.cfg = cfg; a179.cfg = cfg;
    a180.cfg = cfg; a181.cfg = cfg; a182.cfg = cfg; a183.cfg = cfg; a184.cfg = cfg; a185.cfg = cfg; a186.cfg = cfg; a187.cfg = cfg; a188.cfg = cfg; a189.cfg = cfg;
    a190.cfg = cfg; a191.cfg = cfg; a192.cfg = cfg; a193.cfg = cfg; a194.cfg = cfg; a195.cfg = cfg; a196.cfg = cfg; a197.cfg = cfg; a198.cfg = cfg; a199.cfg = cfg;
    a200.cfg = cfg; a201.cfg = cfg; a202.cfg = cfg; a203.cfg = cfg; a204.cfg = cfg; a205.cfg = cfg; a206.cfg = cfg; a207.cfg = cfg; a208.cfg = cfg; a209.cfg = cfg;
    a210.cfg = cfg; a211.cfg = cfg; a212.cfg = cfg; a213.cfg = cfg; a214.cfg = cfg; a215.cfg = cfg; a216.cfg = cfg; a217.cfg = cfg; a218.cfg = cfg; a219.cfg = cfg;
    a220.cfg = cfg; a221.cfg = cfg; a222.cfg = cfg; a223.cfg = cfg; a224.cfg = cfg; a225.cfg = cfg; a226.cfg = cfg; a227.cfg = cfg; a228.cfg = cfg; a229.cfg = cfg;
    a230.cfg = cfg; a231.cfg = cfg; a232.cfg = cfg; a233.cfg = cfg; a234.cfg = cfg; a235.cfg = cfg; a236.cfg = cfg; a237.cfg = cfg; a238.cfg = cfg; a239.cfg = cfg;
    a240.cfg = cfg; a241.cfg = cfg; a242.cfg = cfg; a243.cfg = cfg; a244.cfg = cfg; a245.cfg = cfg; a246.cfg = cfg; a247.cfg = cfg; a248.cfg = cfg; a249.cfg = cfg;
    a250.cfg = cfg; a251.cfg = cfg; a252.cfg = cfg; a253.cfg = cfg; a254.cfg = cfg; a255.cfg = cfg; a256.cfg = cfg; a257.cfg = cfg; a258.cfg = cfg; a259.cfg = cfg;
  endfunction
endclass

module t;
  initial begin
    begin
      // The member objects are randomized together (IEEE 1800-2023 18.5.8)
      SibOwner o;
      SibOwnerFirst f;
      SibSizedOwner z;
      bit [1:0] cycles[$];
      bit [6:0] values[$];
      bit [6:0] elems[$];
      int result;
      o = new;
      f = new;
      z = new;
      for (int i = 0; i < 8; ++i) begin
        result = o.randomize();
        `checkd(result, 1);
        `checkd(o.holder.leaf.y, 1);
        `checkd(o.reader.v, o.holder.leaf.x);
        foreach (o.readers[k]) `checkd(o.readers[k].v, o.holder.leaf.x);
        result = o.reader.randomize(null);
        `checkd(result, 1);
        values.push_back(o.holder.leaf.x);
        result = f.randomize();
        `checkd(result, 1);
        `checkd(f.holder.leaf.y, 1);
        `checkd(f.reader.v, f.holder.leaf.x);
        result = f.reader.randomize(null);
        `checkd(result, 1);
        z.holder.leaf.entries.delete();
        result = z.randomize();
        `checkd(result, 1);
        `checkd(z.holder.leaf.entries.size(), 3);
        `checkd(z.reader.v, z.holder.leaf.x);
        `checkd(z.reader.w, z.holder.leaf.entries[0]);
        result = z.reader.randomize(null);
        `checkd(result, 1);
        elems.push_back(z.holder.leaf.entries[2]);
        // Its member objects are solved once per call
        cycles.push_back(z.cycle.c);
        if (i % 4 == 3) begin
          `checkd(cycles.unique().size(), 4);
          cycles.delete();
        end
      end
      `checkd(values.unique().size() > 1, 1);
      `checkd(elems.unique().size() > 1, 1);
    end

    begin
      // A member object reads the object's own variable
      OwnHolder o;
      int result;
      o = new;
      for (int i = 0; i < 8; ++i) begin
        result = o.randomize();
        `checkd(result, 1);
        `checkd(o.reader.v, o.z);
        result = o.reader.randomize(null);
        `checkd(result, 1);
      end
      o.reader.up = null;
    end

    begin
      // The reader's constraints restrict the object it reads, solved together
      JointOwner o;
      JointNested n;
      JointLeaf outside;
      JointReader lone;
      bit [6:0] x0, v0, y0;
      int result;
      o = new;
      n = new;
      outside = new;
      for (int i = 0; i < 20; ++i) begin
        result = o.randomize();
        `checkd(result, 1);
        `checkd(o.hd.leaf.x < 7'd5, 1'b1);
        `checkd(o.rd.v, o.hd.leaf.x + 7'd1);
      end
      // A failed call restores what the solve set, through the rand class handles
      x0 = o.hd.leaf.x;
      v0 = o.rd.v;
      y0 = o.hd.leaf.y;
      o.fail = 1;
      result = o.randomize();
      `checkd(result, 0);
      `checkd(o.hd.leaf.x, x0);
      `checkd(o.rd.v, v0);
      `checkd(o.hd.leaf.y, y0);
      o.fail = 0;
      // An object not randomized by the call is read as state
      outside.x = 7'd2;
      o.rd.leaf = outside;
      for (int i = 0; i < 4; ++i) begin
        result = o.randomize();
        `checkd(result, 1);
        `checkd(o.rd.v, 3);
        `checkd(outside.x, 2);
      end
      outside.x = 7'd9;
      result = o.randomize();
      `checkd(result, 0);
      `checkd(outside.x, 9);
      o.rd.leaf = o.hd.leaf;
      // Nor with rand_mode off
      o.hd.leaf.x = 7'd4;
      o.hd.leaf.x.rand_mode(0);
      for (int i = 0; i < 4; ++i) begin
        result = o.randomize();
        `checkd(result, 1);
        `checkd(o.hd.leaf.x, 4);
        `checkd(o.rd.v, 5);
      end
      o.hd.leaf.x.rand_mode(1);
      for (int i = 0; i < 4; ++i) begin
        result = o.randomize() with {rd.v == 7'd3;};
        `checkd(result, 1);
        `checkd(o.hd.leaf.x, 2);
      end
      for (int i = 0; i < 8; ++i) begin
        result = n.randomize();
        `checkd(result, 1);
        `checkd(n.hd.leaf.y, 3);
        `checkd(n.mid.rd.v, n.hd.leaf.x + 7'd1);
      end
      // randomize() of the reader alone reads it as state
      lone = o.rd;
      o.hd.leaf.x = 7'd1;
      result = lone.randomize();
      `checkd(result, 1);
      `checkd(lone.v, 2);
      `checkd(o.hd.leaf.x, 1);
      o.rd.leaf = null;
      n.mid.rd.leaf = null;
    end

    begin
      // A merged member reads the container, or an object it holds, after the container's solve
      DerSelf self;
      DerHolder holder;
      int result;
      self = new;
      holder = new;
      for (int i = 0; i < 20; ++i) begin
        result = self.randomize();
        `checkd(result, 1);
        `checkd(self.r.u, self.z);
        result = holder.randomize();
        `checkd(result, 1);
        `checkd(holder.r.w, holder.leaf.x);
      end
      self.r.up = null;
    end

    begin
      // Every one of the many handles is compared with
      Wide w;
      int result;
      w = new;
      for (int i = 0; i < 4; ++i) begin
        result = w.randomize();
        `checkd(result, 1);
        `checkd(w.a0.v, w.cfg.x);
        `checkd(w.a128.v, w.cfg.x);
        `checkd(w.a259.v, w.cfg.x);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
