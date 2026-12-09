package TilelinkC;

import Vector::*;
import ConfigReg::*;
import TlCodec::*;

// TileLink Cached (TL-C) 5-channel coherence directory tracking N/B/T permission states.

interface TlcDirIfc#(numeric type lines, numeric type dw);
  method Action acquire(Bool valid, Bit#(TLog#(lines)) line, Bit#(3) aop, Bit#(3) param, Bit#(1) srcId);
  method Bool probeValid;
  method Bit#(1) probeTarget;
  method Action probeAck(Bit#(1) srcId, Bit#(3) param);
  method Bool grantValid;
  method Bit#(3) grantOp;
  method Bit#(2) grantParam;
  method Bit#(dw) grantData;
  method Action grantAck;
  method Action releaseLine(Bool valid, Bit#(TLog#(lines)) line, Bit#(1) srcId, Bit#(dw) wdata);
  method Bit#(2) lineState(Bit#(TLog#(lines)) line, Bit#(1) srcId);
endinterface

module mkTlcDirectory(TlcDirIfc#(lines, dw));
  Vector#(lines, Vector#(2, Reg#(Bit#(2)))) perms <- replicateM(replicateM(mkConfigReg(permN)));
  Vector#(lines, Reg#(Bit#(dw)))            mem   <- replicateM(mkConfigReg(0));

  Reg#(Bit#(2)) st   <- mkConfigReg(0); // 0=IDLE, 1=PROBE, 2=GRANT, 3=WAIT_E
  Reg#(Bit#(TLog#(lines))) curLine <- mkConfigReg(0);
  Reg#(Bit#(1))  curSrc   <- mkConfigReg(0);
  Reg#(Bit#(3))  curAop   <- mkConfigReg(6);
  Reg#(Bit#(3))  curParam <- mkConfigReg(0);

  method Action acquire(Bool valid, Bit#(TLog#(lines)) line, Bit#(3) aop, Bit#(3) param, Bit#(1) srcId);
    if (st == 0 && valid) begin
      curLine  <= line;
      curSrc   <= srcId;
      curAop   <= aop;
      curParam <= param;
      Bit#(1) other = ~srcId;
      if (perms[line][other] != permN)
        st <= 1;
      else
        st <= 2;
    end
  endmethod

  method Bool probeValid  = (st == 1);
  method Bit#(1) probeTarget = ~curSrc;

  method Action probeAck(Bit#(1) srcId, Bit#(3) param);
    if (st == 1 && srcId == ~curSrc) begin
      perms[curLine][srcId] <= tlcNextPerm(param, permN);
      st <= 2;
    end
  endmethod

  method Bool grantValid     = (st == 2);
  method Bit#(3) grantOp     = tlcGrantOp(curAop);
  method Bit#(2) grantParam  = tlcNextPerm(curParam, permN);
  method Bit#(dw) grantData  = mem[curLine];

  method Action grantAck;
    if (st == 2) begin
      perms[curLine][curSrc] <= tlcNextPerm(curParam, permN);
      st <= 0;
    end
  endmethod

  method Action releaseLine(Bool valid, Bit#(TLog#(lines)) line, Bit#(1) srcId, Bit#(dw) wdata);
    if (valid) begin
      if (perms[line][srcId] == permT)
        mem[line] <= wdata;
      perms[line][srcId] <= permN;
    end
  endmethod

  method Bit#(2) lineState(Bit#(TLog#(lines)) line, Bit#(1) srcId) = perms[line][srcId];
endmodule

endpackage
