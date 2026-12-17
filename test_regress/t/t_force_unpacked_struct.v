// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  integer cyc = 0;

  typedef struct packed {
    bit a;
    bit b;
  } packed_t;

  typedef struct {
    int x;
    logic y;
    int arr[5];
    packed_t pt;
  } struct_t;

  struct_t s_array[3];
  struct_t my_struct;

  // Test loop
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      s_array[1].x = 1;
      s_array[1].arr[2] = 1;
      my_struct.x <= 1;
      my_struct.pt.b <= 1;
    end
    else if (cyc == 1) begin
      `checkh(s_array[1].x, 1);
      `checkh(s_array[1].arr[2], 1);
      `checkh(my_struct.x, 1);
      `checkh(my_struct.pt.b, 1);
    end
    else if (cyc == 2) begin
      force s_array[1].x = 0;
      force s_array[1].arr[2] = 2;
      force my_struct.x = 0;
      force my_struct.pt.b = 0;
    end
    else if (cyc == 3) begin
      `checkh(s_array[1].x, 0);
      s_array[1].x = 1;
      `checkh(s_array[1].arr[2], 2);
      s_array[1].arr[2] = 3;
      `checkh(my_struct.x, 0);
      my_struct.x <= 1;
      `checkh(my_struct.pt.b, 0);
      my_struct.pt.b <= 1;
    end
    else if (cyc == 4) begin
      `checkh(s_array[1].x, 0);
      `checkh(s_array[1].arr[2], 2);
      `checkh(my_struct.x, 0);
      `checkh(my_struct.pt.b, 0);
    end
    else if (cyc == 5) begin
      release s_array[1].x;
      release s_array[1].arr[2];
      release my_struct.x;
      release my_struct.pt.b;
    end
    else if (cyc == 6) begin
      `checkh(s_array[1].x, 0);
      s_array[1].x = 1;
      `checkh(s_array[1].arr[2], 2);
      s_array[1].arr[2] = 4;
      `checkh(my_struct.x, 0);
      my_struct.x <= 1;
      `checkh(my_struct.pt.b, 0);
      my_struct.pt.b <= 1;
    end
    else if (cyc == 7) begin
      `checkh(s_array[1].x, 1);
      `checkh(s_array[1].arr[2], 4);
      `checkh(my_struct.x, 1);
      `checkh(my_struct.pt.b, 1);
    end
    else if (cyc == 8) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Releasing a member of an element of an unpacked array of structs, forced alone, with its
  // element, or with the whole array, leaves the other members forced (IEEE 1800-2023 10.6.2)
  typedef struct {
    logic [4:0] x;
    logic [64:0] y;
  } rm_in_t;
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
    rm_in_t c;
    real r;
  } rm_t;
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
  } rm_net_t;
  rm_t rm_src[3];
  rm_t rm_whole[3];
  rm_t rm_elem[1:2];
  rm_t rm_member[2];
  rm_net_t rm_nsrc[2];
  rm_net_t rm_driver[2];
  wire rm_net_t rm_net[2];
  assign rm_net = rm_driver;
  logic [6:0] rm_va;
  logic [32:0] rm_vb;
  int rm_idx;
  always @(posedge clk) begin
    for (int i = 0; i < 3; ++i) begin
      rm_src[i].a <= 7'(cyc * 3 + i);
      rm_src[i].b <= 33'(cyc * 33'h1_0000_0101 + i);
      rm_src[i].c.x <= 5'(cyc + i);
      rm_src[i].c.y <= {cyc[0], 64'(cyc * 64'h0101_0101_0101_0101 + i)};
      rm_src[i].r <= cyc * 1.5 + i;
    end
    rm_va <= 7'(cyc * 5);
    rm_vb <= 33'(cyc * 33'h1_8000_0003);
    rm_idx <= cyc % 3;
    for (int i = 0; i < 2; ++i) begin
      rm_nsrc[i] <= '{7'(cyc * 3 + i), 33'(cyc * 33'h1_0000_0101 + i)};
      rm_driver[i] <= '{7'(i), 33'(cyc)};
    end
    if (cyc == 1) begin
      foreach (rm_whole[i]) rm_whole[i] = '{default: '0};
      force rm_whole = rm_src;
      force rm_elem[2] = rm_src[2];
      force rm_member[0].a = rm_va;
      force rm_member[0].b = rm_vb;
      force rm_net[1] = rm_nsrc[1];
    end
    else if (cyc == 2) begin
      `checkh(rm_whole[1].b, rm_src[1].b);
      `checkh(rm_whole[rm_idx].c.y, rm_src[rm_idx].c.y);
      `checkh(rm_elem[2].c.x, rm_src[2].c.x);
      `checkh({rm_member[0].a, rm_member[0].b}, {rm_va, rm_vb});
      `checkh(rm_net[1].b, rm_nsrc[1].b);
      release rm_whole[1].a;
      release rm_elem[2].c.y;
      release rm_member[0].a;
      release rm_net[1].a;
      `checkh(rm_whole[1].a, rm_src[1].a);
      `checkh(rm_elem[2].c.y, rm_src[2].c.y);
      `checkh(rm_member[0].a, rm_va);
    end
    else if (cyc >= 3 && cyc <= 5) begin
      // The released member keeps its value, and the others follow their forced values
      `checkh(rm_whole[1].a, 7'(1 * 3 + 1));
      `checkh(rm_whole[1].b, rm_src[1].b);
      `checkh(rm_whole[1].c.y, rm_src[1].c.y);
      `checkh($realtobits(rm_whole[1].r), $realtobits(rm_src[1].r));
      `checkh(rm_whole[0].a, rm_src[0].a);
      `checkh(rm_whole[rm_idx].c.x, rm_src[rm_idx].c.x);
      `checkh(rm_elem[2].c.y, {1'b1, 64'h0101_0101_0101_0103});
      `checkh(rm_elem[2].c.x, rm_src[2].c.x);
      `checkh(rm_elem[2].a, rm_src[2].a);
      `checkh(rm_member[0].a, 7'(5));
      `checkh(rm_member[0].b, rm_vb);
      // A released net member takes its driver's value
      `checkh(rm_net[1].a, 7'(1));
      `checkh(rm_net[1].b, rm_nsrc[1].b);
      if (cyc == 5) begin
        rm_whole[1].a = 7'h55;
        rm_member[0].a = 7'h66;
        `checkh(rm_whole[1].a, 7'h55);
        `checkh(rm_member[0].a, 7'h66);
        `checkh(rm_whole[1].b, rm_src[1].b);
        `checkh(rm_member[0].b, rm_vb);
        release rm_whole;
        release rm_elem[2];
        release rm_member[0];
        release rm_net;
      end
    end
  end

  // Forces of an element of an unpacked array of structures holding an array of structures,
  // and of a member of that array, and a release of a member of the element
  typedef struct {
    logic [4:0] x;
    logic [32:0] y;
  } ra_in_t;
  typedef struct {
    logic [6:0] a;
    ra_in_t sub[2];
    logic [63:0] q;
  } ra_t;
  ra_t ra_src;
  ra_t ra_var[3];
  ra_t ra_driver[3];
  wire ra_t ra_net[3];
  assign ra_net = ra_driver;
  logic [32:0] ra_y;
  always @(posedge clk) begin
    ra_src <= '{7'(cyc), '{'{5'(cyc), 33'(cyc * 3)}, '{5'(cyc + 1), 33'(cyc * 5)}}, 64'(cyc * 7)};
    ra_y <= 33'(cyc * 33'h1_0000_0011);
    for (int i = 0; i < 3; ++i) begin
      ra_driver[i] <= '{7'(i + 8), '{'{5'(i), 33'(i)}, '{5'(i + 1), 33'(i + 1)}}, 64'(i)};
    end
    if (cyc == 1) begin
      for (int i = 0; i < 3; ++i) begin
        ra_var[i] = '{7'(i), '{'{5'(i), 33'(i)}, '{5'(i + 1), 33'(i + 1)}}, 64'(i)};
      end
      force ra_var[1] = ra_src;
      force ra_var[2].sub[1].y = ra_y;
      force ra_net[1] = ra_src;
    end
    else if (cyc == 2) begin
      release ra_var[1].a;
      release ra_net[1].a;
    end
    else if (cyc >= 3 && cyc <= 4) begin
      `checkh(ra_var[1].a, 7'(1));
      `checkh(ra_var[1].q, ra_src.q);
      `checkh(ra_var[1].sub[1].y, ra_src.sub[1].y);
      `checkh(ra_var[0].sub[1].y, 33'(1));
      `checkh(ra_var[2].sub[1].y, ra_y);
      `checkh(ra_var[2].sub[0].y, 33'(2));
      `checkh(ra_net[1].a, 7'(9));
      `checkh(ra_net[1].q, ra_src.q);
      `checkh(ra_net[0].sub[1].y, ra_driver[0].sub[1].y);
    end
  end

  // A force of an element of an unpacked array of packed structures, which are bitwise, and a
  // release of a member of it
  typedef struct packed {
    logic [2:0] h;
    logic [4:0] l;
  } rp_t;
  rp_t rp_arr[3];
  rp_t rp_src;
  always @(posedge clk) begin
    rp_src <= rp_t'(8'(cyc * 37));
    if (cyc == 1) begin
      rp_arr = '{default: '0};
      force rp_arr[1] = rp_src;
    end
    else if (cyc == 2) begin
      release rp_arr[1].h;
    end
    else if (cyc >= 3 && cyc <= 4) begin
      `checkh(rp_arr[1].h, 3'h1);
      `checkh(rp_arr[1].l, rp_src.l);
      `checkh(rp_arr[0], 8'h0);
    end
  end

  // A release of a member never forced, or of bits of a member of an element not forced, leaves
  // the variable as it is (IEEE 1800-2023 10.6.2), and an element holding a chandle is forced
  // and released
  typedef struct {
    logic [6:0] a;
    string s;
  } rn_str_t;
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
  } rn_t;
  rn_str_t rn_str[3];
  rn_t rn_bits[3];
  rn_t rn_none[2];
  typedef struct {
    logic [6:0] a;
    chandle h;
  } rn_ch_t;
  rn_ch_t rn_ch[2];
  rn_ch_t rn_chsrc;
  rn_t rn_src;
  always @(posedge clk) begin
    rn_src <= '{7'(cyc + 1), 33'(cyc * 33'h1_0000_0005)};
    rn_chsrc <= '{7'(cyc + 1), null};
    if (cyc == 1) begin
      foreach (rn_str[i]) rn_str[i] = '{7'(i + 1), "s"};
      foreach (rn_bits[i]) rn_bits[i] = '{7'(i + 5), 33'(i)};
      release rn_str[1].a;
      force rn_bits[0] = rn_src;
      release rn_bits[2].a[3:0];
      foreach (rn_none[i]) rn_none[i] = '{7'(i + 1), 33'(i)};
      release rn_none[1].a[3:0];
      foreach (rn_ch[i]) rn_ch[i] = '{7'(i + 1), null};
      force rn_ch[1] = rn_chsrc;
    end
    else if (cyc == 2) begin
      `checkh(rn_str[1].a, 7'(2));
      `checkh(rn_bits[2].a, 7'(7));
      `checkh(rn_bits[0].b, rn_src.b);
      `checkh(rn_none[1].a, 7'(2));
      `checkh(rn_ch[1].a, rn_chsrc.a);
      release rn_ch[1];
      rn_bits[2].a[3:0] = 4'h9;
    end
    else if (cyc == 3) begin
      `checkh(rn_str[1].s == "s", 1'b1);
      `checkh(rn_bits[2].a, 7'h09);
      `checkh(rn_ch[1].a, 7'(2));
    end
  end

  // A force of bits of an element of an array member of an element, of a net and of a variable,
  // of an element of an unpacked union array and of its widest member, and of an element of an
  // array member of an element holding a chandle
  typedef struct {
    logic [6:0] a;
    logic [30:0] arr2[3];
  } rb_t;
  typedef union {
    logic [63:0] w;
    logic [7:0] b;
  } rb_u_t;
  rb_t rb_d[3:1];
  wire rb_t rb_n[3:1];
  assign rb_n = rb_d;
  rb_t rb_v[3:1];
  rb_u_t rb_u[3];
  rb_u_t rb_usrc;
  typedef struct {
    logic [7:0] arr[2];
    chandle h;
  } rb_ch_t;
  rb_ch_t rb_ch[2];
  logic [3:0] rb_bits;
  always @(posedge clk) begin
    rb_bits <= 4'(cyc * 5);
    rb_usrc.w <= 64'(cyc) * 64'h0101_0101_0101_0101;
    for (int i = 1; i <= 3; ++i) begin
      rb_d[i] <= '{7'(i + cyc), '{31'(cyc), 31'h200 + 31'(cyc), 31'h300 + 31'(i)}};
    end
    if (cyc == 1) begin
      for (int i = 1; i <= 3; ++i) rb_v[i] = '{7'(i), '{31'h100, 31'h200 + 31'(i), 31'h300}};
      foreach (rb_u[i]) rb_u[i].w = 64'(i) | 64'h1111_0000_0000_0000;
      force rb_n[2].arr2[1][3:0] = rb_bits;
      force rb_v[2].arr2[1][3:0] = rb_bits;
      force rb_u[2] = rb_usrc;
      force rb_u[1].w = rb_usrc.w;
      foreach (rb_ch[i]) rb_ch[i] = '{'{8'(i), 8'(i + 4)}, null};
      force rb_ch[1].arr[0] = {4'h0, rb_bits};
    end
    else if (cyc >= 2 && cyc <= 3) begin
      `checkh(rb_n[2].arr2[1], {rb_d[2].arr2[1][30:4], rb_bits});
      `checkh(rb_n[2].arr2[0], rb_d[2].arr2[0]);
      `checkh(rb_n[2].a, rb_d[2].a);
      `checkh(rb_v[2].arr2[1], {27'h20, rb_bits});
      `checkh(rb_v[2].arr2[2], 31'h300);
      `checkh(rb_v[1].arr2[1], 31'h201);
      `checkh(rb_u[0].w, 64'h1111_0000_0000_0000);
      `checkh(rb_u[2].w, rb_usrc.w);
      `checkh(rb_u[1].w, rb_usrc.w);
      `checkh(rb_ch[1].arr[0], {4'h0, rb_bits});
      `checkh(rb_ch[1].arr[1], 8'h5);
      if (cyc == 3) begin
        release rb_n[2].arr2[1][3:0];
        release rb_v[2].arr2[1][3:0];
        release rb_u[2];
        release rb_u[1].w;
        release rb_ch[1].arr[0];
      end
    end
    else if (cyc == 4) begin
      `checkh(rb_n[2].arr2[1], rb_d[2].arr2[1]);
      `checkh(rb_v[2].arr2[1], {27'h20, 4'(2 * 5)});
      `checkh(rb_u[2].w, 64'(2) * 64'h0101_0101_0101_0101);
      `checkh(rb_u[1].w, 64'(2) * 64'h0101_0101_0101_0101);
      `checkh(rb_ch[1].arr[0], 8'(2 * 5));
    end
  end

  // Forces of bits of members of elements, of a variable and of a net, beside forces of members
  // and of bits of an element of an array member, whose flattened index is another element's
  typedef struct packed {
    logic [2:0] h;
    logic [4:0] l;
  } rq_pk_t;
  typedef struct {
    logic [6:0] a;
    rq_pk_t p;
    logic [64:0] c;
    logic [30:0] arr2[3];
  } rq_t;
  rq_t rq_v[3];
  rq_t rq_d[2];
  wire rq_t rq_n[2];
  assign rq_n = rq_d;
  logic [9:0] rq_bits;
  logic [6:0] rq_a;
  always @(posedge clk) begin
    rq_bits <= 10'(cyc * 37);
    rq_a <= 7'(cyc + 7'h20);
    for (int i = 0; i < 2; ++i) begin
      rq_d[i] <= '{7'(i + cyc), 8'(cyc), 65'(cyc) << 60, '{31'(i), 31'(cyc), 31'h3}};
    end
    if (cyc == 1) begin
      foreach (rq_v[i]) rq_v[i] = '{7'(i), 8'(i), 65'(i), '{31'h100, 31'h200, 31'h300}};
      force rq_v[1].a[3:0] = rq_bits[3:0];
      force rq_v[1].p.l = rq_bits[4:0];
      force rq_v[1].c[64:55] = rq_bits;
      force rq_v[0].arr2[2][3:0] = rq_bits[3:0];
      force rq_v[2].a = rq_a;
      force rq_v[2].c = {rq_bits, 55'h1};
      force rq_n[1].c[64:61] = rq_bits[3:0];
    end
    else if (cyc >= 2 && cyc <= 3) begin
      `checkh(rq_v[1].a, {3'h0, rq_bits[3:0]});
      `checkh(rq_v[1].p, {3'h0, rq_bits[4:0]});
      `checkh(rq_v[1].c, {rq_bits, 55'h1});
      `checkh(rq_v[0].arr2[2], {27'h30, rq_bits[3:0]});
      `checkh(rq_v[0].a, 7'h0);
      `checkh(rq_v[2].a, rq_a);
      `checkh(rq_v[2].p, 8'h2);
      `checkh(rq_v[2].arr2[2], 31'h300);
      `checkh(rq_v[2].c, {rq_bits, 55'h1});
      `checkh(rq_n[1].c, {rq_bits[3:0], rq_d[1].c[60:0]});
      `checkh(rq_n[1].a, rq_d[1].a);
      if (cyc == 3) begin
        release rq_v[1].a[3:0];
        release rq_v[1].c[64:55];
        release rq_v[2].a;
        release rq_n[1].c[64:61];
      end
    end
    else if (cyc == 4) begin
      // The released bits and member keep their values, the others stay forced
      `checkh(rq_v[1].a, {3'h0, 4'(2 * 37)});
      `checkh(rq_v[1].c, {10'(2 * 37), 55'h1});
      `checkh(rq_v[1].p, {3'h0, rq_bits[4:0]});
      `checkh(rq_v[2].a, 7'(2 + 7'h20));
      `checkh(rq_v[2].c, {rq_bits, 55'h1});
      `checkh(rq_n[1].c, rq_d[1].c);
      rq_v[1].a = 7'h7f;
      rq_v[2].a = 7'h7e;
    end
    else if (cyc == 5) begin
      `checkh(rq_v[1].a, 7'h7f);
      `checkh(rq_v[2].a, 7'h7e);
    end
  end

  // Forces of members continuously assigned, beside members written procedurally
  typedef struct {
    logic [6:0] a;
    logic [32:0] b;
    logic [64:0] c;
  } rc_t;
  rc_t rc_v[3];
  rc_t rc_s;
  logic [6:0] rc_da;
  logic [32:0] rc_db;
  logic [64:0] rc_dc;
  assign rc_v[0].a = rc_da;
  assign rc_v[1].b = rc_db;
  assign rc_v[2].c = rc_dc;
  assign rc_s.b = rc_db;
  always @(posedge clk) begin
    rc_da <= 7'(cyc * 3);
    rc_db <= 33'(cyc) * 33'h1_0000_0003;
    rc_dc <= {1'b1, 64'(cyc)};
    if (cyc == 1) begin
      rc_v[0].b = 33'h1;
      rc_v[1].a = 7'h11;
      rc_v[1].c = 65'h12;
      rc_v[2].a = 7'h21;
      rc_s.a = 7'h31;
      force rc_v[0].a = 7'h55;
      force rc_v[1].b = 33'h0_6666_6666;
      force rc_v[2].c = 65'h1_7777_7777_7777_7777;
      force rc_s.b = 33'h1_5555_5555;
    end
    else if (cyc >= 2 && cyc <= 3) begin
      `checkh(rc_v[0].a, 7'h55);
      `checkh(rc_v[1].b, 33'h0_6666_6666);
      `checkh(rc_v[2].c, 65'h1_7777_7777_7777_7777);
      `checkh(rc_s.b, 33'h1_5555_5555);
      `checkh(rc_v[0].b, 33'h1);
      `checkh(rc_v[1].a, 7'h11);
      `checkh(rc_v[1].c, 65'h12);
      `checkh(rc_v[2].a, 7'h21);
      `checkh(rc_s.a, 7'h31);
      if (cyc == 3) begin
        release rc_v[0].a;
        release rc_v[1].b;
        release rc_v[2].c;
        release rc_s.b;
        rc_v[1].a = 7'h13;
      end
    end
    else if (cyc >= 4 && cyc <= 5) begin
      // The released members follow their drivers
      `checkh(rc_v[0].a, rc_da);
      `checkh(rc_v[1].b, rc_db);
      `checkh(rc_v[2].c, rc_dc);
      `checkh(rc_s.b, rc_db);
      `checkh(rc_v[1].a, 7'h13);
      `checkh(rc_v[1].c, 65'h12);
    end
  end

  // A member written by an always_comb copy of a net, forced and released: the force holds
  // while the net changes, and the next copy after the release takes effect
  typedef struct {
    logic [6:0] a;
    logic [6:0] b;
  } rw_t;
  rw_t rw[3];
  logic [6:0] rw_d;
  wire [6:0] rw_n = rw_d;
  always_comb rw[1].b = rw_n;
  always @(posedge clk) begin
    rw_d <= 7'(cyc * 3);
    if (cyc == 1) begin
      rw[1].a = 7'h22;
      force rw[1].b = 7'h66;
    end
    else if (cyc >= 2 && cyc <= 3) begin
      `checkh(rw[1].b, 7'h66);
      `checkh(rw[1].a, 7'h22);
      if (cyc == 3) release rw[1].b;
    end
    else if (cyc >= 5 && cyc <= 6) begin
      `checkh(rw[1].b, rw_n);
      `checkh(rw[1].a, 7'h22);
    end
  end

endmodule
