// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2014 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkg(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%g' exp='%g'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  string s;

  integer cyc = 0;

  // Check constification
  // verilog_format: off
  initial begin
    s="1234"; `checkh(s.len(),4);
    s="ab7CD"; `checks(s.toupper(), "AB7CD");
    s="ab7CD"; `checks(s.tolower(), "ab7cd");
    s="1234"; s.putc(-1, "z"); `checks(s, "1234");
    s="1234"; s.putc(4, "z"); `checks(s, "1234");
    s="1234"; s.putc(2, 0); `checks(s, "1234");
    s="1234"; s.putc(2, "z"); `checks(s, "12z4");
    s="1234"; `checkh(s.getc(-1), 0);
    s="1234"; `checkh(s.getc(4), 0);
    s="1234"; `checkh(s.getc(2), "3");
    s="b"; if (s.compare("a") <= 0) $stop;
    s="b"; if (s.compare("b") != 0) $stop;
    s="b"; if (s.compare("c") >= 0) $stop;
    s="b"; if (s.compare("A") <= 0) $stop;
    s="b"; if (s.compare("B") <= 0) $stop;
    s="b"; if (s.compare("C") <= 0) $stop;
    s="B"; if (s.compare("a") >= 0) $stop;
    s="B"; if (s.compare("b") >= 0) $stop;
    s="B"; if (s.compare("c") >= 0) $stop;
    s="b"; if (s.icompare("A") < 0) $stop;
    s="b"; if (s.icompare("B") != 0) $stop;
    s="b"; if (s.icompare("C") >= 0) $stop;
    s="abcd"; `checks(s.substr(-1,1), "");
    s="abcd"; `checks(s.substr(1,0), "");
    s="abcd"; `checks(s.substr(1,4), "");
    s="abcd"; `checks(s.substr(2,3), "cd");
    s="101"; `checkh(s.atoi(), 'd101);
    s="101"; `checkh(s.atohex(), 'h101);
    s="101"; `checkh(s.atooct(), 'o101);
    s="101"; `checkh(s.atobin(), 'b101);
    s="1.23"; `checkg(s.atoreal(), 1.23);
    s="1_234.56"; `checkg(s.atoreal(), 1234.56);
    s="1_000_000.5"; `checkg(s.atoreal(), 1000000.5);
    s.itoa(123); `checks(s, "123");
    s.hextoa(123); `checks(s, "7b");
    s.octtoa(123); `checks(s, "173");
    s.bintoa(123); `checks(s, "1111011");
    s.realtoa(1.23); `checks(s, "1.23");
    s = "bAr";
    s = s.toupper; `checks(s, "BAR");
    s = s.tolower; `checks(s, "bar");
  end
  // verilog_format: on

  // Mutating methods on a string that is not a simple variable
  class Cls;
    string m;
  endclass

  typedef struct {string m;} str_t;

  initial begin
    Cls c;
    str_t st;
    string arr[3];
    string que[$];
    string assoc[string];
    string dyn[];
    c = new;
    c.m.itoa(123);
    `checks(c.m, "123");
    c.m.hextoa(31);
    `checks(c.m, "1f");
    c.m.octtoa(65);
    `checks(c.m, "101");
    c.m.bintoa(5);
    `checks(c.m, "101");
    c.m.realtoa(1.23);
    `checks(c.m, "1.23");
    c.m = "1234";
    c.m.putc(2, "z");
    `checks(c.m, "12z4");
    st.m.hextoa(33);
    `checks(st.m, "21");
    st.m = "abcde";
    st.m.putc(1, "Z");
    `checks(st.m, "aZcde");
    arr[2].itoa(77);
    `checks(arr[2], "77");
    arr[1] = "wxyz";
    arr[1].putc(3, "Q");
    `checks(arr[1], "wxyQ");
    que.push_back("abc");
    que[0].putc(0, "Z");
    `checks(que[0], "Zbc");
    que[0].itoa(5);
    `checks(que[0], "5");
    assoc["k"] = "abc";
    assoc["k"].putc(1, "Y");
    `checks(assoc["k"], "aYc");
    assoc["n"].hextoa(255);
    `checks(assoc["n"], "ff");
    dyn = new[2];
    dyn[1].itoa(7);
    `checks(dyn[1], "7");
  end

  // A string reached through an index or a handle with a side effect is reached once, written
  // by putc or through an index
  int calls;
  function automatic int countedIndex(int i);
    ++calls;
    return i;
  endfunction
  function automatic Cls countedHandle(Cls c);
    ++calls;
    return c;
  endfunction

  initial begin
    string sq[$];
    string sa[3];
    string sd[];
    string sm[int];
    Cls c;
    sq.push_back("abc");
    sq.push_back("def");
    calls = 0;
    sq[countedIndex(1)].putc(0, "X");
    `checkd(calls, 1);
    `checks(sq[1], "Xef");
    calls = 0;
    sq[countedIndex(0)][2] = "Y";
    `checkd(calls, 1);
    `checks(sq[0], "abY");
    sq[0][1] = "Z";
    `checks(sq[0], "aZY");
    calls = 0;
    sq[countedIndex(0)].putc(1, 0);
    sq[countedIndex(0)].putc(3, "X");
    sq[countedIndex(0)].putc(-1, "X");
    sq[countedIndex(0)].putc(1000000000, "X");
    sq[countedIndex(0)][1000000000] = "X";
    `checkd(calls, 5);
    `checks(sq[0], "aZY");
    sa[2] = "ghi";
    calls = 0;
    sa[countedIndex(2)].putc(1, "W");
    `checkd(calls, 1);
    `checks(sa[2], "gWi");
    sd = new[2];
    sd[1] = "jkl";
    calls = 0;
    sd[countedIndex(1)].putc(2, "V");
    `checkd(calls, 1);
    `checks(sd[1], "jkV");
    sm[5] = "mno";
    calls = 0;
    sm[countedIndex(5)].putc(0, "U");
    `checkd(calls, 1);
    `checks(sm[5], "Uno");
    calls = 0;
    sm[countedIndex(5)][1] = "T";
    `checkd(calls, 1);
    `checks(sm[5], "UTo");
    `checkd(sm.num(), 1);
    c = new;
    c.m = "pqr";
    calls = 0;
    countedHandle(c).m.putc(1, "S");
    `checkd(calls, 1);
    `checks(c.m, "pSr");
    calls = 0;
    sq[$ - countedIndex(-1)].putc(0, "Q");
    `checkd(calls, 1);
    `checkd(sq.size(), 3);
  end

  // An element is looked up once, also where the lookup inserts it
  initial begin
    string sa[int];
    string sw[*];
    string sq[$];
    sa = '{default: "abc"};
    sa[sa.num()].putc(1, "X");
    `checkd(sa.num(), 1);
    `checks(sa[0], "aXc");
    sa[sa.num()][1] = "W";
    `checkd(sa.num(), 2);
    `checks(sa[1], "aWc");
    sw = '{default: "def"};
    sw[sw.num()].putc(0, "Y");
    `checkd(sw.num(), 1);
    `checks(sw[0], "Yef");
    sq.push_back("ghi");
    sq[sq.size()].putc(0, "Z");
    `checkd(sq.size(), 2);
    `checks(sq[0], "ghi");
    sq[$ - (-1)].putc(0, "Z");
    `checkd(sq.size(), 3);
  end

  // putc reads its string, so a change of the string wakes the process (IEEE 1800-2023 9.4.2.2)
  // verilator lint_off UNOPTFLAT
  string ss;
  // verilator lint_on UNOPTFLAT
  always @* ss.putc(1, "X");
  int scyc = 0;
  always @(posedge clk) begin
    scyc <= scyc + 1;
    if (scyc == 1) begin
      ss = "abc";
    end
    else if (scyc == 2) begin
      `checks(ss, "aXc");
      ss = "uvw";
    end
    else if (scyc == 3) begin
      `checks(ss, "uXw");
    end
  end

`ifdef VERILATOR
  // An index of an arbitrary C++ expression is evaluated once
  int ci;
  initial begin
    string sq[$];
    string sm[int];
    sq.push_back("abc");
    ci = $c32(0);
    sq[$c32("0*(", ci, "++)")].putc(0, "X");
    `checkd(ci, 1);
    `checks(sq[0], "Xbc");
    ci = $c32(0);
    sq[$c32("0*(", ci, "++)")][1] = "Y";
    `checkd(ci, 1);
    `checks(sq[0], "XYc");
    sm[0] = "def";
    ci = $c32(0);
    sm[$c32("0*(", ci, "++)")].putc(2, "Z");
    `checkd(ci, 1);
    `checks(sm[0], "deZ");
    `checkd(sm.num(), 1);
  end

  // Also for a string reached by such an index, which wakes the process on its change
  // verilator lint_off UNOPTFLAT
  string sx[2];
  // verilator lint_on UNOPTFLAT
  always @* sx[$c32(1)].putc(0, "Y");
  int xcyc = 0;
  always @(posedge clk) begin
    xcyc <= xcyc + 1;
    if (xcyc == 1) begin
      sx[1] = "abc";
    end
    else if (xcyc == 2) begin
      `checks(sx[1], "Ybc");
      sx[1] = "uvw";
    end
    else if (xcyc == 3) begin
      `checks(sx[1], "Yvw");
    end
  end

  // As an extension, a string that is a value, not a variable, is evaluated once, and its
  // source is left unchanged
  int vcalls;
  str_t sv;
  function automatic str_t countedValue();
    ++vcalls;
    return sv;
  endfunction
  function automatic str_t value(str_t v);
    return v;
  endfunction
  initial begin
    sv.m = "uvw";
    vcalls = 0;
    str_t'(countedValue()).m.putc(0, "Q");
    `checkd(vcalls, 1);
    `checks(sv.m, "uvw");
    vcalls = 0;
    countedValue().m.putc(1, "R");
    `checkd(vcalls, 1);
    `checks(sv.m, "uvw");
    value(sv).m.putc(2, "S");
    `checks(sv.m, "uvw");
  end
`endif

  // Check runtime
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      // Setup
      s = "1234";
    end
    else if (cyc == 1) begin
      `checkh(s.len(), 4);
    end
    else if (cyc == 2) begin
      s.putc(-1, "z");
    end
    else if (cyc == 3) begin
      `checks(s, "1234");
      s.putc(4, "z");
    end
    else if (cyc == 4) begin
      `checks(s, "1234");
      s.putc(2, 0);
    end
    else if (cyc == 5) begin
      `checks(s, "1234");
      s.putc(2, "z");
    end
    else if (cyc == 6) begin
      `checks(s, "12z4");
    end
    else if (cyc == 7) begin
      `checkh(s.getc(-1), 0);
      `checkh(s.getc(4), 0);
      `checkh(s.getc(2), "z");
      s = "ab3CD";
    end
    else if (cyc == 8) begin
      `checks(s.toupper(), "AB3CD");
      `checks(s.tolower(), "ab3cd");
      s = "b";
    end
    else if (cyc == 9) begin
      if (s.compare("a") <= 0) $stop;
      if (s.compare("b") != 0) $stop;
      if (s.compare("c") >= 0) $stop;
      if (s.compare("A") <= 0) $stop;
      if (s.compare("B") <= 0) $stop;
      if (s.compare("C") <= 0) $stop;
      if (s.icompare("A") < 0) $stop;
      if (s.icompare("B") != 0) $stop;
      if (s.icompare("C") >= 0) $stop;
      s = "abcd";
    end
    else if (cyc == 10) begin
      `checks(s.substr(-1, 1), "");
      `checks(s.substr(1, 0), "");
      `checks(s.substr(1, 4), "");
      `checks(s.substr(2, 3), "cd");
      s = "101";
    end
    else if (cyc == 11) begin
      `checkh(s.atoi(), 'd101);
      `checkh(s.atohex(), 'h101);
      `checkh(s.atooct(), 'o101);
      `checkh(s.atobin(), 'b101);
      s = "1.23";
    end
    else if (cyc == 12) begin
      `checkg(s.atoreal(), 1.23);
      s = "1_234.56";
      `checkg(s.atoreal(), 1234.56);
      s = "1_000_000.5";
      `checkg(s.atoreal(), 1000000.5);
    end
    else if (cyc == 13) begin
      s.itoa(123);
    end
    else if (cyc == 14) begin
      `checks(s, "123");
      s.hextoa(123);
    end
    else if (cyc == 15) begin
      `checks(s, "7b");
      s.octtoa(123);
    end
    else if (cyc == 16) begin
      `checks(s, "173");
      s.bintoa(123);
    end
    else if (cyc == 17) begin
      `checks(s, "1111011");
      s.realtoa(1.23);
    end
    else if (cyc == 18) begin
      `checks(s, "1.23");
    end
    else if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  initial begin
    // An int, integer or byte argument keeps the carry of a narrower value (IEEE 1800-2023 6.16)
    string cs;
    logic [1:0] i2;
    logic [3:0] n4;
    logic signed [1:0] s2;
    logic [2:0] j3;
    logic [30:0] a31;
    i2 = 2'($urandom_range(2, 2));
    n4 = 4'($urandom_range(12, 12));
    s2 = 2'($urandom_range(3, 3));
    j3 = 3'($urandom_range(1, 1));
    a31 = 31'($urandom_range(32'h7fff_ffff, 32'h7fff_ffff));
    cs = "abcdef";
    `checkh(cs.getc(i2 + i2), "e");
    `checks(cs.substr(i2 + i2, i2 + i2 + 1), "ef");
    `checks(cs.substr(i2, i2 + i2), "cde");
    cs.putc(i2 + i2, "z");
    `checks(cs, "abcdzf");
    cs.putc(0, n4 + n4);
    `checkh(cs.getc(0), 8'd24);
    cs.itoa(i2 + i2);
    `checks(cs, "4");
    cs.hextoa(n4 + n4);
    `checks(cs, "18");
    cs.octtoa(i2 + i2);
    `checks(cs, "4");
    cs.bintoa(i2 + i2);
    `checks(cs, "100");
    // The argument is converted to a signed integer
    cs.itoa(~i2);
    `checks(cs, "-3");
    cs.hextoa(~i2);
    `checks(cs, "fffffffd");
    cs.octtoa(~i2);
    `checks(cs, "37777777775");
    cs.itoa(s2);
    `checks(cs, "-1");
    cs.bintoa(s2);
    `checks(cs, "11111111111111111111111111111111");
    cs.itoa(32'hffff_fffd);
    `checks(cs, "-3");
    cs.itoa(-i2);
    `checks(cs, "-2");
    cs.itoa(j3 - i2);
    `checks(cs, "-1");
    cs.itoa(a31 + a31);
    `checks(cs, "-2");
    cs.itoa('{31: 1'b1, 1: 1'b1, default: 1'b0});
    `checks(cs, "-2147483646");
    // A string index is the same int index as of getc() and putc()
    cs = "abcdef";
    `checkh(cs[i2+i2], cs.getc(i2 + i2));
    `checkh(cs[i2+i2], "e");
    cs[i2+i2] = "z";
    `checks(cs, "abcdzf");
  end
endmodule
