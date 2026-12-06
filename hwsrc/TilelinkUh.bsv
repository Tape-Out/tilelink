package TilelinkUh;

import MemIf::*;
import Tilelink::*;

interface TluhSlavePins#(numeric type aw, numeric type dw, numeric type sw);
  (* always_ready, always_enabled, prefix = "" *)
  method Action a_in((* port = "a_valid" *)   Bool               av,
                     (* port = "a_opcode" *)  Bit#(3)            op,
                     (* port = "a_param" *)   Bit#(3)            param,
                     (* port = "a_size" *)    Bit#(4)            size,
                     (* port = "a_source" *)  Bit#(sw)           source,
                     (* port = "a_address" *) Bit#(aw)           address,
                     (* port = "a_mask" *)    Bit#(TDiv#(dw, 8)) mask,
                     (* port = "a_data" *)    Bit#(dw)           data,
                     (* port = "a_corrupt" *) Bool               corrupt);
  (* always_ready, result = "a_ready" *)   method Bool     a_ready;
  (* always_ready, result = "d_valid" *)   method Bool     d_valid;
  (* always_ready, result = "d_opcode" *)  method Bit#(3)  d_opcode;
  (* always_ready, result = "d_param" *)   method Bit#(2)  d_param;
  (* always_ready, result = "d_size" *)    method Bit#(4)  d_size;
  (* always_ready, result = "d_source" *)  method Bit#(sw) d_source;
  (* always_ready, result = "d_sink" *)    method Bit#(1)  d_sink;
  (* always_ready, result = "d_denied" *)  method Bool     d_denied;
  (* always_ready, result = "d_data" *)    method Bit#(dw) d_data;
  (* always_ready, result = "d_corrupt" *) method Bool     d_corrupt;
  (* always_ready, always_enabled, prefix = "" *)
  method Action d_in((* port = "d_ready" *) Bool dr);
endinterface

typedef struct {
  Bit#(3)            op;
  Bit#(3)            param;
  Bit#(4)            size;
  Bit#(sw)           source;
  Bit#(aw)           address;
  Bit#(TDiv#(dw, 8)) mask;
  Bit#(dw)           data;
  Bool               corrupt;
} TluhA#(numeric type aw, numeric type dw, numeric type sw) deriving (Bits);

typedef struct {
  Bit#(3)  opcode;
  Bit#(4)  size;
  Bit#(sw) source;
  Bool     denied;
  Bit#(dw) data;
  Bool     corrupt;
} TluhD#(numeric type dw, numeric type sw) deriving (Bits);

function Bit#(dw) amoEval(Bit#(3) op, Bit#(3) param, Bit#(dw) oldV, Bit#(dw) newV);
  Int#(dw)  sOld = unpack(oldV);
  Int#(dw)  sNew = unpack(newV);
  UInt#(dw) uOld = unpack(oldV);
  UInt#(dw) uNew = unpack(newV);
  if (op == opArith) begin
    case (param)
      3'd0: return (sOld < sNew) ? oldV : newV; // MIN
      3'd1: return (sOld > sNew) ? oldV : newV; // MAX
      3'd2: return (uOld < uNew) ? oldV : newV; // MINU
      3'd3: return (uOld > uNew) ? oldV : newV; // MAXU
      default: return pack(uOld + uNew);        // ADD
    endcase
  end else begin
    case (param)
      3'd0: return oldV ^ newV; // XOR
      3'd1: return oldV | newV; // OR
      3'd2: return oldV & newV; // AND
      default: return newV;     // SWAP
    endcase
  end
endfunction

typedef enum {
  UIdle,
  UGetReq, UGetWait, UGetRsp,
  UPutReq, UPutWait, UPutBeat, UPutRsp,
  UAmoRdReq, UAmoRdWait, UAmoWrReq, UAmoWrWait, UAmoRsp
} UhSt deriving (Bits, Eq);

module mkTluhBindT#(MemTarget#(aw, dw, sw) t)(TluhSlavePins#(aw, dw, sw))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw));

  Wire#(Maybe#(TluhA#(aw, dw, sw))) aIn <- mkDWire(tagged Invalid);
  Wire#(Bool)                       dIn <- mkDWire(False);

  Reg#(UhSt)               st      <- mkReg(UIdle);
  Reg#(TluhA#(aw, dw, sw)) cur     <- mkReg(unpack(0));
  Reg#(Bit#(8))            beat    <- mkReg(0);
  Reg#(Bit#(8))            nBeats  <- mkReg(1);
  Reg#(Bool)               wrErr   <- mkReg(False);
  Reg#(Bit#(dw))           oldData <- mkReg(0);
  Reg#(TluhD#(dw, sw))     dR      <- mkReg(unpack(0));

  Bit#(4) logBeat = fromInteger(valueOf(TLog#(TDiv#(dw, 8))));
  Bit#(3) sz3 = truncate(logBeat);

  function Bit#(8) calcBeats(Bit#(4) s);
    return (s <= logBeat) ? 8'd1 : (8'd1 << (s - logBeat));
  endfunction

  rule drive_t;
    Bit#(aw) beatAddr = cur.address + (zeroExtend(beat) << logBeat);
    case (st)
      UGetReq: t.req(True, MemReq {
        addr: beatAddr, write: False, wdata: 0, wstrb: 0,
        len: nBeats - 1, size: sz3, burst: 2'b01, id: cur.source,
        last: (beat + 1 == nBeats), lock: False, amo: 0, prot: 0, cache: 0 });
      UPutReq: t.req(True, MemReq {
        addr: beatAddr, write: True, wdata: cur.data, wstrb: cur.mask,
        len: nBeats - 1, size: sz3, burst: 2'b01, id: cur.source,
        last: (beat + 1 == nBeats), lock: False, amo: 0, prot: 0, cache: 0 });
      UAmoRdReq: t.req(True, MemReq {
        addr: cur.address, write: False, wdata: 0, wstrb: 0,
        len: 0, size: sz3, burst: 2'b01, id: cur.source,
        last: False, lock: False, amo: {cur.op[1:0], cur.param}, prot: 0, cache: 0 });
      UAmoWrReq: t.req(True, MemReq {
        addr: cur.address, write: True, wdata: amoEval(cur.op, cur.param, oldData, cur.data), wstrb: cur.mask,
        len: 0, size: sz3, burst: 2'b01, id: cur.source,
        last: True, lock: False, amo: {cur.op[1:0], cur.param}, prot: 0, cache: 0 });
      default: t.req(False, unpack(0));
    endcase
  endrule

  rule step;
    case (st)
      UIdle: begin
        if (aIn matches tagged Valid .a) begin
          cur <= a;
          beat <= 0;
          nBeats <= calcBeats(a.size);
          wrErr <= a.corrupt;
          if (a.op == opGet) st <= UGetReq;
          else if (a.op == opPutFull || a.op == opPutPartial) begin
            if (a.corrupt) begin
              dR <= TluhD { opcode: opAck, size: a.size, source: a.source, denied: True, data: 0, corrupt: False };
              st <= UPutRsp;
            end else st <= UPutReq;
          end else if (a.op == opArith || a.op == opLogic) st <= UAmoRdReq;
          else begin
            dR <= TluhD { opcode: opAck, size: a.size, source: a.source, denied: True, data: 0, corrupt: False };
            st <= UPutRsp;
          end
        end
      end
      UGetReq: if (t.ready) st <= UGetWait;
      UGetWait: if (t.rspValid) begin
        dR <= TluhD { opcode: opAckData, size: cur.size, source: cur.source,
                      denied: t.rsp.err, data: t.rsp.rdata, corrupt: t.rsp.err };
        st <= UGetRsp;
      end
      UGetRsp: if (dIn) begin
        if (beat + 1 == nBeats) st <= UIdle;
        else begin
          beat <= beat + 1;
          st <= UGetReq;
        end
      end
      UPutReq: if (t.ready) st <= UPutWait;
      UPutWait: if (t.rspValid) begin
        Bool errNow = wrErr || t.rsp.err;
        wrErr <= errNow;
        if (beat + 1 == nBeats) begin
          dR <= TluhD { opcode: opAck, size: cur.size, source: cur.source,
                        denied: errNow, data: 0, corrupt: False };
          st <= UPutRsp;
        end else begin
          beat <= beat + 1;
          st <= UPutBeat;
        end
      end
      UPutBeat: if (aIn matches tagged Valid .a) begin
        cur <= a;
        if (a.corrupt) wrErr <= True;
        st <= UPutReq;
      end
      UPutRsp: if (dIn) st <= UIdle;
      UAmoRdReq: if (t.ready) st <= UAmoRdWait;
      UAmoRdWait: if (t.rspValid) begin
        oldData <= t.rsp.rdata;
        if (t.rsp.err) begin
          dR <= TluhD { opcode: opAckData, size: cur.size, source: cur.source,
                        denied: True, data: 0, corrupt: True };
          st <= UAmoRsp;
        end else st <= UAmoWrReq;
      end
      UAmoWrReq: if (t.ready) st <= UAmoWrWait;
      UAmoWrWait: if (t.rspValid) begin
        dR <= TluhD { opcode: opAckData, size: cur.size, source: cur.source,
                      denied: t.rsp.err, data: t.rsp.err ? 0 : oldData, corrupt: t.rsp.err };
        st <= UAmoRsp;
      end
      UAmoRsp: if (dIn) st <= UIdle;
    endcase
  endrule

  method Action a_in(Bool av, Bit#(3) op, Bit#(3) param, Bit#(4) size,
                     Bit#(sw) source, Bit#(aw) address, Bit#(TDiv#(dw, 8)) mask,
                     Bit#(dw) data, Bool corrupt);
    aIn <= av ? tagged Valid TluhA { op: op, param: param, size: size, source: source,
                                     address: address, mask: mask, data: data, corrupt: corrupt }
              : tagged Invalid;
  endmethod
  method Bool     a_ready   = (st == UIdle) || (st == UPutBeat);
  method Bool     d_valid   = (st == UGetRsp) || (st == UPutRsp) || (st == UAmoRsp);
  method Bit#(3)  d_opcode  = dR.opcode;
  method Bit#(2)  d_param   = 0;
  method Bit#(4)  d_size    = dR.size;
  method Bit#(sw) d_source  = dR.source;
  method Bit#(1)  d_sink    = 0;
  method Bool     d_denied  = dR.denied;
  method Bit#(dw) d_data    = dR.data;
  method Bool     d_corrupt = dR.corrupt;
  method Action d_in(Bool dr); dIn <= dr; endmethod
endmodule

endpackage
