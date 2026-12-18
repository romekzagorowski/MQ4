#property strict
#property script_show_inputs
#property version "1.03"

// Consolidation Detector - MQL4 script, not an EA.
// Scan closed bars chronologically; draw one rectangle per detected episode.

input int    LookbackBars       = 0;     // 0 = all loaded chart history.
input int    MinBars            = 8;
input int    ATRPeriod          = 14;
input double MaxRangeATR        = 3.0;
input double MaxEfficiencyRatio = 0.30;
input double MaxNormalizedSlope = 0.50;
input double RectangleTrim      = 0.10;  // Fraction of extreme highs/lows excluded from the drawn box.
input double WickOutlierATR     = 0.25;  // 0 = disable isolated wick trimming.
input double BreakoutTolerance  = 0.20;  // In units of pre-consolidation ATR.
input color  RectangleColor     = clrBlue;
input bool   DrawInBackground   = false;
input bool   DeletePrevious     = true;

const string PREFIX = "CD_v1_";

struct ConsolidationMetrics
{
   double high;
   double low;
   double atr;
   double widthATR;
   double efficiency;
   double normalizedSlope;
};

// newest is the MT4 shift of the last (most recent) bar in the window.
// x = 0 at the oldest bar, x = count-1 at the newest bar.
bool Measure(const int newest, const int count, ConsolidationMetrics &m)
{
   const int oldest = newest + count - 1;
   m.atr = iATR(_Symbol, _Period, ATRPeriod, oldest + 1);
   if(m.atr <= 0.0)
      return false;

   m.high = MathMax(High[oldest], High[oldest - 1]);
   m.low  = MathMin(Low[oldest], Low[oldest - 1]);
   double secondHigh = MathMin(High[oldest], High[oldest - 1]);
   double secondLow  = MathMax(Low[oldest], Low[oldest - 1]);
   double bodyHigh = MathMax(Open[oldest], Close[oldest]);
   double bodyLow  = MathMin(Open[oldest], Close[oldest]);

   double path = 0.0;
   double sumY = 0.0;
   double sumXY = 0.0;
   double base = Close[oldest];

   for(int x = 0; x < count; ++x)
   {
      int shift = oldest - x;
      if(x >= 2)
      {
         if(High[shift] >= m.high)
         {
            secondHigh = m.high;
            m.high = High[shift];
         }
         else
            secondHigh = MathMax(secondHigh, High[shift]);

         if(Low[shift] <= m.low)
         {
            secondLow = m.low;
            m.low = Low[shift];
         }
         else
            secondLow = MathMin(secondLow, Low[shift]);
      }

      bodyHigh = MathMax(bodyHigh, MathMax(Open[shift], Close[shift]));
      bodyLow  = MathMin(bodyLow, MathMin(Open[shift], Close[shift]));

      // Center prices around the first close for numerical stability.
      double y = Close[shift] - base;
      sumY  += y;
      sumXY += x * y;

      if(x > 0)
         path += MathAbs(Close[shift] - Close[shift + 1]);
   }

   // Ignore at most one isolated wick on each side, but never cut
   // through any candle body. Repeated extremes remain part of the range.
   if(WickOutlierATR > 0.0 && count >= 3)
   {
      double robustHigh = MathMax(secondHigh, bodyHigh);
      double robustLow  = MathMin(secondLow, bodyLow);
      double threshold = WickOutlierATR * m.atr;

      if(m.high - robustHigh > threshold)
         m.high = robustHigh;
      if(robustLow - m.low > threshold)
         m.low = robustLow;
   }

   const double width = m.high - m.low;
   if(width <= 0.0)
      return false;

   const double n = count;
   const double sumX = n * (n - 1.0) / 2.0;
   const double sumXX = n * (n - 1.0) * (2.0 * n - 1.0) / 6.0;
   const double slope = (n * sumXY - sumX * sumY) /
                        (n * sumXX - sumX * sumX);

   m.widthATR = width / m.atr;
   m.efficiency = (path > 0.0)
                  ? MathAbs(Close[newest] - Close[oldest]) / path
                  : 0.0;
   m.normalizedSlope = MathAbs(slope) * (n - 1.0) / width;

   return true;
}

bool IsConsolidation(const ConsolidationMetrics &m)
{
   return m.widthATR <= MaxRangeATR &&
          m.efficiency <= MaxEfficiencyRatio &&
          m.normalizedSlope <= MaxNormalizedSlope;
}

void ClearPreviousRectangles()
{
   ObjectsDeleteAll(0, PREFIX, 0, OBJ_RECTANGLE);
}

// Nominal end of the last included bar (not the next observed open,
// which could be separated by a weekend or other market closure).
datetime BarEnd(const int shift)
{
   return Time[shift] + PeriodSeconds(_Period);
}

// Refine the drawn box using its complete episode, without changing
// the detection or breakout boundaries used by the state machine.
void RefineRectangleBounds(const int oldest, const int newest,
                           const ConsolidationMetrics &m,
                           double &high, double &low)
{
   high = m.high;
   low = m.low;
   int count = oldest - newest + 1;
   int trim = (int)MathFloor(count * RectangleTrim);
   if(trim < 1 || trim * 2 >= count)
      return;

   double highs[], lows[];
   if(ArrayResize(highs, count) != count ||
      ArrayResize(lows, count) != count)
      return;

   for(int i = 0; i < count; ++i)
   {
      int shift = newest + i;
      highs[i] = High[shift];
      lows[i]  = Low[shift];
   }

   if(!ArraySort(highs, WHOLE_ARRAY, 0, MODE_ASCEND) ||
      !ArraySort(lows, WHOLE_ARRAY, 0, MODE_ASCEND))
      return;

   // Shrink only inward: do not expand beyond detection bounds.
   double trimmedHigh = MathMin(high, highs[count - 1 - trim]);
   double trimmedLow  = MathMax(low, lows[trim]);
   if(trimmedHigh > trimmedLow)
   {
      high = trimmedHigh;
      low = trimmedLow;
   }
}

bool DrawRectangle(const int oldest, const int newest,
                   const ConsolidationMetrics &m, const bool active)
{
   string name = PREFIX + IntegerToString((long)Time[oldest]);
   double rectHigh, rectLow;
   RefineRectangleBounds(oldest, newest, m, rectHigh, rectLow);

   // When DeletePrevious=false, update matching rectangles instead
   // of creating duplicates.
   ResetLastError();
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_RECTANGLE, 0,
                       Time[oldest], rectHigh, BarEnd(newest), rectLow))
      {
         Print("Cannot create ", name, ": ", GetLastError());
         return false;
      }
   }
   else
   {
      if(!ObjectMove(0, name, 0, Time[oldest], rectHigh) ||
         !ObjectMove(0, name, 1, BarEnd(newest), rectLow))
      {
         Print("Cannot update ", name, ": ", GetLastError());
         return false;
      }
   }

   ObjectSetInteger(0, name, OBJPROP_COLOR, RectangleColor);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_BACK, DrawInBackground);
   ObjectSetInteger(0, name, OBJPROP_FILL, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);

   string info = StringFormat(
      "Consolidation%s\nBars: %d\nRange/ATR: %.2f\nER: %.3f\nSlope: %.3f",
      active ? " (active)" : "",
      oldest - newest + 1,
      m.widthATR, m.efficiency, m.normalizedSlope);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, info);

   return true;
}

void OnStart()
{
   if(MinBars < 2 || LookbackBars < 0 || (LookbackBars > 0 && LookbackBars < MinBars) || ATRPeriod < 1 ||
      MaxRangeATR <= 0.0 ||
      MaxEfficiencyRatio < 0.0 || MaxEfficiencyRatio > 1.0 ||
      MaxNormalizedSlope < 0.0 || BreakoutTolerance < 0.0 || WickOutlierATR < 0.0 ||
      RectangleTrim < 0.0 || RectangleTrim >= 0.5)
   {
      Print("Consolidation Detector: invalid input parameters.");
      return;
   }

   // Reserve enough older history to calculate the reference ATR.
   int oldestAvailable = Bars - ATRPeriod - 2;
   int scanOldest = (LookbackBars == 0) ? oldestAvailable : LookbackBars;
   if(scanOldest > oldestAvailable)
      scanOldest = oldestAvailable;

   if(scanOldest < MinBars)
   {
      Print("Consolidation Detector: not enough historical data.");
      return;
   }

   if(DeletePrevious)
      ClearPreviousRectangles();

   bool active = false;
   int eligibleBars = 0;
   int episodeOldest = -1;
   int episodeNewest = -1;
   ConsolidationMetrics episode;
   int rectangles = 0;

   // MT4 series: larger shift = older bar. Do not use open bar 0.
   for(int shift = scanOldest; shift >= 1; --shift)
   {
      if(IsStopped())
         break;

      if(active)
      {
         double tolerance = BreakoutTolerance * episode.atr;

         // Bounds are frozen at detection. Wick excursions do not end
         // an episode; a close outside the tolerated bounds does.
         if(Close[shift] > episode.high + tolerance ||
            Close[shift] < episode.low  - tolerance)
         {
            if(DrawRectangle(episodeOldest, episodeNewest, episode, false))
               ++rectangles;

            active = false;
            eligibleBars = 0; // Do not include breakout in next window.
         }
         else
         {
            episodeNewest = shift;
         }
         continue;
      }

      ++eligibleBars;
      if(eligibleBars < MinBars)
         continue;

      ConsolidationMetrics candidate;
      if(!Measure(shift, MinBars, candidate) ||
         !IsConsolidation(candidate))
         continue;

      episode = candidate;
      episodeOldest = shift + MinBars - 1;
      episodeNewest = shift;
      active = true;
   }

   if(active && !IsStopped())
   {
      if(DrawRectangle(episodeOldest, episodeNewest, episode, true))
         ++rectangles;
   }

   ChartRedraw(0);
   PrintFormat("Consolidation Detector: %d rectangle(s), %d closed bars scanned.",
               rectangles, scanOldest);
}





