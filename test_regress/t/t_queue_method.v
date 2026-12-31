// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

class Cls;
  int x;
  function new(int a);
    x = a;
  endfunction
endclass

function automatic bit [94:0] bump(input bit [94:0] value);
  /* verilator no_inline_task */
  return value + 95'd1;
endfunction

module t (
    input clk
);
  typedef struct packed {int x, y;} point;
  typedef struct packed {
    point p;
    int z;
  } point_3d;

  initial begin
    bit [94:0] wide_q[$];
    bit [94:0] wide_qv[$];

    wide_q = '{95'h1_0000_0000_0000_0000, 95'h4};
    wide_qv = wide_q.find with ($clog2(item) > 32);
    `checkh(wide_qv.size(), 1);
    `checkh(wide_qv[0], 95'h1_0000_0000_0000_0000);
    wide_qv = wide_q.find with ($clog2(bump(item)) == 65);
    `checkh(wide_qv.size(), 1);
    `checkh(wide_qv[0], 95'h1_0000_0000_0000_0000);
    wide_qv = wide_q.find(vl_wide_input) with ($clog2(vl_wide_input) > 32);
    `checkh(wide_qv.size(), 1);
    `checkh(wide_qv[0], 95'h1_0000_0000_0000_0000);
  end

  initial begin
    int q[$];
    int qe[$];  // Empty
    int qv[$];  // Value returns
    int qvunused[$];  // Value returns (unused)
    int qi[$];  // Index returns
    int i;
    bit b;
    string string_q[$];
    string string_qv[$];
    string string_qe[$];
    point_3d points_q[$];  // Same as q and qv, but complex value type
    point_3d points_qv[$];
    Cls cls;
    Cls cls_q[$];
    Cls cls_qv[$];

    points_q.push_back(point_3d'{point'{1, 2}, 3});
    points_q.push_back(point_3d'{point'{2, 3}, 5});
    points_q.push_back(point_3d'{point'{1, 4}, 5});


    cls = new(1);
    cls_q.push_back(cls);
    cls = new(2);
    cls_q.push_back(cls);
    cls = new(1);
    cls_q.push_back(cls);

    string_q.push_back("a");
    string_q.push_back("A");
    string_q.push_back("b");

    q = '{1, 2, 2, 4, 3};
    `checkp(q, "'{'h1, 'h2, 'h2, 'h4, 'h3}");

    // sort/rsort with clause is the field to use for the sorting
    q.sort;
    `checkp(q, "'{'h1, 'h2, 'h2, 'h3, 'h4}");
    q.sort with (10 - item);
    `checkp(q, "'{'h4, 'h3, 'h2, 'h2, 'h1}");
    q.sort(x) with (10 - x);
    `checkp(q, "'{'h4, 'h3, 'h2, 'h2, 'h1}");
    qe.sort(x) with (10 - x);
    `checkp(qe, "'{}");
    q.rsort;
    `checkp(q, "'{'h4, 'h3, 'h2, 'h2, 'h1}");
    q.rsort with (10 - item);
    `checkp(q, "'{'h1, 'h2, 'h2, 'h3, 'h4}");
    qe.rsort(x) with (10 - x);
    `checkp(q, "'{'h1, 'h2, 'h2, 'h3, 'h4}");

    q = '{2, 2, 4, 1, 3};
    qv = q.unique;
    `checkp(qv, "'{'h2, 'h4, 'h1, 'h3}");
    qv = qe.unique;
    `checkh(qv.size(), 0);
    qv = q.unique(x) with (x % 2);
    `checkh(qv.size(), 2);
    string_qv = string_q.unique(s) with (s.toupper);
    `checkh(string_qv.size(), 2);
    qi = q.unique_index;
    qv.sort;
    // According to IEEE 1800-2023 7.12.1, it is not specified which index of duplicated value should be returned
    `checkh(qi.size(), 4);
    qi.delete(1);
    `checkp(qi, "'{'h0, 'h3, 'h4}");
    qi = qe.unique_index;
    `checkh(qi.size(), 0);
    qi = q.unique_index (x) with (x % 3);
    qv.sort;
    `checkh(qi.size(), 3);
    cls_qv = cls_q.unique with (item.x);
    `checkh(cls_qv.size(), 2);
    cls_qv = cls_q.unique with (item.x < 10);
    `checkh(cls_qv.size(), 1);
    qi = cls_q.unique_index with (item.x % 2);
    qi.sort;
    `checkp(qi, "'{'h0, 'h1}");

    q.reverse;
    `checkp(q, "'{'h3, 'h1, 'h4, 'h2, 'h2}");
    qe.reverse;
    `checkh(qe.size(), 0);
    q.shuffle();
    q.sort;
    `checkp(q, "'{'h1, 'h2, 'h2, 'h3, 'h4}");
    qe.shuffle();
    `checkh(qe.size(), 0);

    // These require an with clause or are illegal
    // TODO add a lint check that with clause is provided
    qv = q.find with (item == 2);
    `checkp(qv, "'{'h2, 'h2}");
    qv = q.find with (item[0] == 1);
    `checkp(qv, "'{'h1, 'h3}");
    qv = q.find_first with (item == 2);
    `checkp(qv, "'{'h2}");
    points_qv = points_q.find_first with (item.z == 5);
    `checkh(points_qv[0].p.y, 3);
    points_qv = points_q.find_first with (item.p.x == 1);
    `checkh(points_qv[0].p.y, 2);
    qv = q.find_last with (item == 2);
    `checkp(qv, "'{'h2}");
    string_qv = string_q.find_last(s) with (s.tolower() == "a");
    `checks(string_qv[0], "A");

    qv = q.find with (item == 20);
    `checkh(qv.size, 0);
    qv = q.find_first with (item == 20);
    `checkh(qv.size, 0);
    qv = q.find_last with (item == 20);
    `checkh(qv.size, 0);

    // Check gate eater with Lambda variable removal
    qvunused = q.find with (item == 20);

    qi = q.find_index with (item == 2);
    qi.sort;
    `checkp(qi, "'{'h1, 'h2}");
    qi = q.find_first_index with (item == 2);
    `checkp(qi, "'{'h1}");
    qi = q.find_last_index with (item == 2);
    `checkp(qi, "'{'h2}");

    i = 2;
    qi = q.find_index with (item == i);
    qi.sort;
    `checkp(qi, "'{'h1, 'h2}");

    qi = q.find_index with (item == 20);
    qi.sort;
    `checkh(qi.size, 0);
    qi = q.find_first_index with (item == 20);
    `checkh(qi.size, 0);
    qi = q.find_last_index with (item == 20);
    `checkh(qi.size, 0);

    qi = q.find_index with (item.index == 2);
    `checkp(qi, "'{'h2}");
    // Index results and item.index are int (IEEE 1800-2023 7.12.1, 7.12.4)
    qi = q.find_last_index with (item == 2);
    `checkh(qi[0] - 3 < 0, 1'b1);
    qi = q.unique_index;
    `checkh(qi[0] - 5 < 0, 1'b1);
    qi = q.find_index with (item.index - 2 < 0);
    qi.sort;
    `checkp(qi, "'{'h0, 'h1}");
    `checkh(q.sum with (int'(item.index - 2 < 0)), 2);
    `checks($typename(q.map with (item.index)), "int$[$]");
    `checks($typename(string_q.find_index with (item == "a")), "int$[$]");
    qi = q.find_index with (item.index == item);
    `checkp(qi, "'{'h2, 'h3, 'h4}");

    qv = q.min;
    `checkp(qv, "'{'h1}");
    qv = q.min(x) with (x + 1);
    `checkp(qv, "'{'h1}");
    qv = q.max;
    `checkp(qv, "'{'h4}");
    qv = q.max(x) with ((x % 4) + 100);
    `checkp(qv, "'{'h3}");
    qv = qe.min;
    `checkp(qv, "'{}");
    qv = qe.max;
    `checkp(qv, "'{}");

    begin  // item.index is each element's index (IEEE 1800-2023 7.12.4)
      int iq[$];
      int iqv[$];
      iq = '{5, 4, 3, 2, 1};
      iqv = iq.min with (4 - item.index);
      `checkp(iqv, "'{'h1}");
      iqv = iq.max with (item.index);
      `checkp(iqv, "'{'h1}");
      iqv = iq.unique with (item.index / 2);
      `checkp(iqv, "'{'h5, 'h3, 'h1}");
    end

    string_qv = string_q.min;
    `checks(string_qv[0], "A");
    string_qv = string_q.min(x) with (int'(x[0]) + 10);
    `checks(string_qv[0],"A");
    string_qv = string_q.max;
    `checks(string_qv[0], "b");
    string_qv = string_q.max(x) with (int'(x[0]) + 10);
    `checks(string_qv[0],"b");
    string_qv = string_qe.min;
    `checkp(string_qv,"'{}");
    string_qv = string_qe.max;
    `checkp(string_qv,"'{}");

    // Reduction methods
    i = q.sum;
    `checkh(i, 32'hc);
    i = q.sum with (item + 1);
    `checkh(i, 32'h11);
    i = q.sum(myi) with (myi + 1);
    `checkh(i, 32'h11);
    i = q.sum with (1);  // unused 'index'
    `checkh(i, 32'h5);
    i = q.sum(unused) with (1);  // unused 'unused'
    `checkh(i, 32'h5);

    i = q.product;
    `checkh(i, 32'h30);
    i = q.product with (item + 1);
    `checkh(i, 32'h168);

    i = qe.sum;
    `checkh(i, 32'h0);
    i = qe.sum with (item + 1);
    `checkh(i, 32'h0);

    i = qe.product;
    `checkh(i, 32'h0);
    i = qe.product with (item + 1);
    `checkh(i, 32'h0);

    begin
      // Extension, IEEE 1800-2023 7.12.3 only defines reduction of integral elements
      real rq[$];
      rq = '{1.5, 2.25};
      `checkh(rq.sum == 3.75, 1'b1);
    end

    q = '{32'b1100, 32'b1010};
    i = q.and;
    `checkh(i, 32'b1000);
    i = q.and with (item + 1);
    `checkh(i, 32'b1001);
    i = q.or;
    `checkh(i, 32'b1110);
    i = q.or with (item + 1);
    `checkh(i, 32'b1111);
    i = q.xor;
    `checkh(i, 32'b0110);
    i = q.xor with (item + 1);
    `checkh(i, 32'b0110);

    i = qe.and;
    `checkh(i, 32'b0);
    i = qe.and with (item + 1);
    `checkh(i, 32'b0);
    i = qe.or;
    `checkh(i, 32'b0);
    i = qe.or with (item + 1);
    `checkh(i, 32'b0);
    i = qe.xor;
    `checkh(i, 32'b0);
    i = qe.xor with (item + 1);
    `checkh(i, 32'b0);

    q = '{1, 2};
    qe = '{1, 2};
    `checkh(q == qe, 1'b1);
    `checkh(q != qe, 1'b0);

    string_q = {"a", "bc", "def", "ghij"};

    i = string_q.sum with (item.len);
    `checkh(i, 10);
    i = string_q.product with (item.len);
    `checkh(i, 24);
    b = string_q.sum with (item == "bc");
    `checkh(b, 1'b1);
    b = string_q.sum with (item == "");
    `checkh(b, 1'b0);
    b = string_q.product with (item inside {"a", "bc", "def"});
    `checkh(b, 1'b0);
    b = string_q.product with (item inside {"a", "bc", "def", "ghij"});
    `checkh(b, 1'b1);

    // map method
    q = '{1, 2, 3, 4, 5};
    qv = q.map() with (item * 2);
    `checkp(qv, "'{'h2, 'h4, 'h6, 'h8, 'ha}");
    qv = q.map(x) with (x + x.index);
    `checkp(qv, "'{'h1, 'h3, 'h5, 'h7, 'h9}");
    qe.delete();
    qv = qe.map() with (item * 2);
    `checkh(qv.size, 0);
    begin  // unique and unique_index of queues that differ in length or element order
      int qq[$][$];
      int qqv[$][$];
      int qqi[$];
      int lng[$];
      int shrt[$];
      for (int j = 0; j < 4096; ++j) lng.push_back(-1);
      shrt.push_back(-1);
      qq = '{lng, shrt, lng, shrt, '{0, 9}, '{9, 0}, '{0, 9}};
      qqv = qq.unique;
      `checkh(qqv.size, 4);
      qqi = qq.unique_index;
      `checkh(qqi.size, 4);
    end
    begin  // unique of dynamic arrays and of string queues
      int qd[$][];
      int qdv[$][];
      string qs[$][$];
      string qsv[$][$];
      int lng[];
      lng = new[4096];
      qd = '{lng, '{0}, lng, '{0}};
      qdv = qd.unique;
      `checkh(qdv.size, 2);
      qs = '{'{"b", "a"}, '{"a", "b"}, '{"b"}, '{"a", "b"}, '{"b", "a"}};
      qsv = qs.unique;
      `checkh(qsv.size, 3);
    end
    begin  // unique of fixed-size arrays that differ in element order
      int qa[$][2];
      int qav[$][2];
      qa = '{'{0, 9}, '{9, 0}, '{0, 9}, '{9, 0}};
      qav = qa.unique;
      `checkh(qav.size, 2);
    end

    begin
      // A NaN is equal to no value, so is unique
      real nan;
      real rq[$];
      real rqv[$];
      int nq[$];
      int nqv[$];
      real dr[];
      real drv[$];
      nan = $bitstoreal(64'h7ff8_0000_0000_0001);
      rq = '{nan, 1.5, nan, 1.5};
      rqv = rq.unique;
      `checkh(rqv.size(), 3);
      `checkh(rqv.find with (item != item).size(), 2);
      `checkh(rqv.find with (item == 1.5).size(), 1);
      nqv = rq.unique_index;
      nqv.sort;
      `checkh(nqv == '{0, 1, 2} || nqv == '{0, 2, 3}, 1'b1);
      nq = '{4, 7, 9};
      nqv = nq.unique with (item < 8 ? nan : 2.5);
      nqv.sort;
      `checkh(nqv.size(), 3);
      `checkh(nqv[0], 'h4);
      `checkh(nqv[1], 'h7);
      `checkh(nqv[2], 'h9);
      nqv = nq.unique_index with (item < 8 ? nan : 2.5);
      nqv.sort;
      `checkh(nqv.size(), 3);
      `checkh(nqv[0], 'h0);
      `checkh(nqv[1], 'h1);
      `checkh(nqv[2], 'h2);
      dr = '{nan, 3.0, nan};
      drv = dr.unique;
      `checkh(drv.size(), 3);
      `checkh(drv.find with (item == 3.0).size(), 1);
      // Negative values and infinities are not NaNs, so a duplicate is not unique
      rq = '{-1.5, -1.5, $bitstoreal(64'h7ff0_0000_0000_0000), $bitstoreal(64'h7ff0_0000_0000_0000),
             $bitstoreal(64'hfff0_0000_0000_0000), $bitstoreal(64'hfff0_0000_0000_0000)};
      rqv = rq.unique;
      `checkh(rqv.size(), 3);
      `checkh(rqv.find with ($realtobits(item) == $realtobits(-1.5)).size(), 1);
      `checkh(rqv.find with ($realtobits(item) == 64'h7ff0_0000_0000_0000).size(), 1);
      `checkh(rqv.find with ($realtobits(item) == 64'hfff0_0000_0000_0000).size(), 1);
      nqv = rq.unique_index;
      nqv.sort;
      `checkh(nqv.size(), 3);
      `checkh(nqv[0] >= 0 && nqv[0] < 2 && nqv[1] / 2 == 1 && nqv[2] / 2 == 2, 1'b1);
    end
    // A pushed or inserted value is converted as assigned to an element, so extended by its
    // own signedness (IEEE 1800-2023 7.10.2, 10.7)
    begin
      byte sbyte;
      logic signed [6:0] s7;
      logic [6:0] u7;
      bit [7:0] ubyte;
      logic [31:0] lq[$];
      bit [32:0] bq[$];
      int iq[$];
      sbyte = -3;
      s7 = -7'sd2;
      u7 = 7'd125;
      ubyte = 8'hfd;
      lq.push_back(sbyte);
      lq.push_front(sbyte);
      lq.insert(1, sbyte);
      lq.insert(3, ubyte);
      bq.push_back(s7);
      bq.push_front(ubyte);
      bq.push_back(u7 + u7);
      bq.insert(0, u7 + u7);
      iq.push_back(u7 + u7);
      iq.insert(0, s7);
      `checkh(lq[0], 32'hffff_fffd);
      `checkh(lq[1], 32'hffff_fffd);
      `checkh(lq[2], 32'hffff_fffd);
      `checkh(lq[3], 32'h0000_00fd);
      `checkh(bq[0], 33'd250);
      `checkh(bq[1], 33'h0_0000_00fd);
      `checkh(bq[2], 33'h1_ffff_fffe);
      `checkh(bq[3], 33'd250);
      `checkh(iq[0], -2);
      `checkh(iq[1], 250);
    end
    begin
      // An insert() or delete() index is an integer argument, so keeps its carry
      typedef struct packed {logic [7:0] a;} ps8_t;
      int iq[$];
      logic [6:0] index;
      index = 7'($urandom_range(64, 64));
      iq = '{1, 2, 3};
      iq.insert(index + index, 9);
      `checkh(iq.size(), 3);
      `checkh(iq[0], 1);
      iq.delete(index + index);
      `checkh(iq.size(), 3);
      index = 7'($urandom_range(1, 1));
      iq.insert(index + index, 9);
      `checkh(iq[2], 9);
      iq.delete(index + index);
      `checkh(iq[2], 3);
      // An explicitly typed assignment pattern index keeps its own type, so a negative one
      // leaves the queue unchanged
      // verilator lint_off WIDTHEXPAND
      iq.delete(byte '{0: 1'b1, default: 1'b0});
      // verilator lint_on WIDTHEXPAND
      `checkh(iq.size(), 2);
      `checkh(iq[1], 3);
      iq = {};
      for (int k = 0; k < 200; ++k) iq.push_back(k);
      // verilator lint_off WIDTHEXPAND
      iq.delete(byte '{7: 1'b1, default: 1'b0});
      // verilator lint_on WIDTHEXPAND
      `checkh(iq.size(), 200);
      // verilator lint_off WIDTHEXPAND
      iq.delete(ps8_t '{a: 8'h80});
      // verilator lint_on WIDTHEXPAND
      `checkh(iq.size(), 199);
      `checkh(iq[128], 129);
    end
    begin
      // A wider-than-64-bit element type with an offset range, with a value that is not constant
      typedef logic [80:10] wide_t;
      wide_t wq[$];
      wide_t expected;
      byte value;
      value = byte'($urandom) | 8'h80;
      expected = wide_t'(value);
      wq.push_back(value);
      wq.insert(0, value);
      `checkh(wq[0], expected);
      `checkh(wq[1], expected);
      `checkh(wq[1][80:41], 40'hff_ffff_ffff);
    end
  end

  always @(posedge clk) begin
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
