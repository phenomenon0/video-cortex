#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-11-unraveling-knit-with-a-dropped-stitch
// Dropped stockinette stitch | a single course snakes through adjacent loops.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
precision highp int; uniform float uTime,uOpen; uniform int uCamMode,uLightMode;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sat(float x) { return clamp(x,0.,1.); }
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
mat2 turn(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
float aa(float d,float footprint) { return 1.-smoothstep(-footprint*.55,footprint*.55,d); }
vec3 spline(vec3 a,vec3 b,vec3 c,vec3 d,float t) {
    return .5*((2.*b)+(-a+c)*t+(2.*a-5.*b+4.*c-d)*t*t+(-a+3.*b-3.*c+d)*t*t*t);
}

// Orthographic depth test for a round swept yarn. Arc length transports the ply
// phase across segment boundaries; the normal is reconstructed from the tube.
struct Yarn {
    float z, coverage, side, crown, phase;
    vec3 normal, dye, axis;
};
Yarn emptyYarn() { return Yarn(-1000.,0.,0.,0.,0.,vec3(0,0,1),vec3(0),vec3(1,0,0)); }
void strand(inout Yarn hit,vec2 p,vec3 a,vec3 b,float radius,float u,float pitch,
            float fp,vec3 dye,vec3 ta,vec3 tb,float du) {
    vec3 v=b-a;
    // The irregular boundary is continuous across adjoining swept segments.
    radius*=.994+.012*noise(p*31.);
    float len=max(length(v),.00001);
    vec3 axis=v/len;
    float projected=max(dot(v.xy,v.xy),.0000001);
    float along=dot(p-a.xy,v.xy)/projected;
    vec2 across=vec2(-v.y,v.x)/sqrt(projected);
    float signedDistance=dot(p-a.xy,across);
    float dist=length(p-a.xy-sat(along)*v.xy);
    if(dist>radius+.61*fp)return;
    // Front intersection of an orthographic ray with the infinite cylinder.
    // Beyond a segment end the spherical cap closes the sweep continuously.
    float height=sqrt(max(0.,radius*radius-signedDistance*signedDistance))*len/sqrt(projected);
    float t=along+height*v.z/(len*len);
    float z=a.z+along*v.z+height;
    if(t<0. || t>1.) {
        t=sat(t);
        vec3 end=a+t*v;
        vec2 radial=p-end.xy;
        z=end.z+sqrt(max(0.,radius*radius-dot(radial,radial)));
    }
    float coverage=aa(dist-radius,fp);
    if(coverage<.002) return;
    // Fractional edge samples must not punch holes in a solid lower strand.
    float depth=z-(1.-coverage)*radius;
    if(depth<=hit.z) return;
    vec3 n=normalize(vec3(p,z)-(a+t*v)+vec3(0.,0.,.000001));
    axis=normalize(mix(ta,tb,t));
    across=normalize(vec2(-axis.y,axis.x));
    float side=clamp(dot(p-a.xy-t*v.xy,across)/radius,-1.,1.);
    float adjust=dot(vec3(p,z)-a-t*v,axis);
    float helix=(u+t*du+adjust)*pitch+3.*asin(side);
    n=normalize(n+vec3(across,0.)*.19*sin(helix)*exp(-.10*sq(min(pitch*fp,10.))));
    hit=Yarn(depth,coverage,side,max(0.,n.z),helix,n,dye,axis);
}
float pull;
vec3 knot(int k,vec2 id){
 float t=float(k)*.1;
 const vec3 nodes[11]=vec3[11](
 vec3(-.50,0,-.19),vec3(-.30,.032,-.205),vec3(-.139,.215,.177),
 vec3(-.239,.536,.248),vec3(-.284,.882,-.135),vec3(0,1.025,-.20),
 vec3(.284,.882,-.135),vec3(.239,.536,.248),vec3(.139,.215,.177),
 vec3(.30,.032,-.205),vec3(.50,0,-.19));
 vec3 v=nodes[clamp(k,0,10)];
 float row=id.y*.714;
 float gap=(.355+.275*pull)*smoothstep(-1.55,.45,row);
 if(id.x==0. && id.y>=0.){
   float a=sin(PI*t);
   v=vec3((t-.5)*(1.+2.*gap),a*(.14-.21*pull+.23*hash(id+2.))+.093*sin(TAU*t+id.y)*a,-.19-a*(.61-.66*pull));
 }else{
   if(id.x==0. && id.y==-1.){
     v.x*=1.+.35*sin(PI*t);
     v.y-=.016*sin(PI*t);
     v.z+=.51*sin(PI*t);
   }
   // Share both endpoints even through the flare below the run.
   if(id.x==0.)v.x+=gap*(2.*t-1.)*pow(abs(2.*t-1.),3.);
   else v.x+=id.x+sign(id.x)*(.355+.275*pull)*smoothstep(-1.55,.45,row+.67*v.y);
 }
 v.y+=row+.49*smoothstep(-1.,0.,id.y)*exp(-.42*max(id.y,0.)-.83*sq(v.x));
 // The shared feet move with the courses either side of the break.
 float seat=sin(PI*t);
 v.x+=.058*seat*sin(id.x*1.7+id.y*2.1);
 v.y+=seat*.063*(hash(id+11.)-.5);
 v.z+=seat*.056*sin(id.x+2.3*id.y);
 return v;
}
// Offset-cone visibility against the actual surrounding stitch paths.
vec2 visibility(vec3 pos,vec3 n,vec3 key,vec2 cell){
 float sh=1.,ao=1.;
 vec3 probe=pos+n*.178;
 for(int j=-2;j<=1;j++)for(int i=-2;i<=2;i++){
  vec2 id=cell+vec2(i,j);
  vec3 a=knot(0,id),b=a,cc=knot(1,id);
  if(abs(pos.x-a.x-.5)>1.53 && id.x!=0.)continue;
  for(int k=0;k<10;k++){
   vec3 d=knot(min(k+2,10),id);
   vec3 m=spline(a,b,cc,d,.5);
   vec3 q=mix(m,.5*(b+cc),.27);
   vec3 v=cc-b;
   vec3 r=q-probe;
   ao=min(ao,length(r-v*clamp(dot(r,v)/dot(v,v),-.5,.5)));
   vec3 w=v-key*dot(v,key);
   vec3 f=q-pos-.024*n;
   f-=v*clamp(dot(f,w)/max(1.e-6,dot(w,w)),-.5,.5);
   float z=dot(f,key);
   if(z>0.) sh=min(sh,smoothstep(-.52,.52,(length(f-key*z)-.172)/max(.06,z)));
   a=b;b=cc;cc=d;
  }
 }
 return vec2(sh,smoothstep(.12,.354,ao));
}
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
void main(){
 pull=.5-.5*cos(TAU*fract(uTime/3.));
 float fp=(uCamMode==1?2.45:6.35)/uResolution.y;
 vec2 g=turn(.23)*(gl_FragCoord.xy-.5*uResolution)*fp+vec2(.05,.12);
 g.x+=.135*sin(g.y*1.36+.37*g.x)+.035*sin(g.x*2.6+g.y*2.);
 g.y+=.102*sin(g.x*1.44-.41*g.y)+.075*cos(g.x*.8+g.y*1.5);
 g+=.041*(vec2(noise(g*1.65),noise(g*1.8+9.))-.5);
 Yarn hit=emptyYarn();
 vec2 cell=floor(vec2(g.x-sign(g.x)*(.355+.275*pull)*smoothstep(-1.55,.45,g.y)+.5,g.y/.714));
 vec3 c=vec3(.091,.069,.059)*(.83+.21*noise(g*.7));
 if(uLightMode==3)c=vec3(.85,.746,.605)*(.88+.08*noise(g*.64));
 float lint=0.,lintZ=-9.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
  vec2 id=cell+vec2(i,j);
  vec3 a=knot(0,id),b=a,cc=knot(1,id);
  if(abs(g.x-a.x-.5)>1.03 && id.x!=0.)continue;
  float u=hash(id);
  vec3 dye=vec3(.82,.48,.288)*(.85+.23*hash(id));
  for(int k=0;k<10;k++){
   vec3 d=knot(min(k+2,10),id);
   vec3 prev=b,ta=normalize(cc-a);
   for(int l=1;l<=3;l++){
    vec3 next=spline(a,b,cc,d,float(l)/3.);
    float t=float(l)/3.;
    vec3 tb=normalize(spline(a,b,cc,d,t+.015)-spline(a,b,cc,d,t-.015));
    bool bar=id.x==0. && id.y>=0.;
    float du=bar?.077:length(next-prev);
    float rad=.18;
    if(bar)rad-=.018*smoothstep(0.,.46,.5+(.355+.275*pull)*smoothstep(-1.55,.45,id.y*.714)-abs(g.x));
    strand(hit,g,prev,next,rad,u,29.,fp,dye,ta,tb,du);
    // Loose fibres emerge tangentially and curl back into the yarn.
    if(length(g-prev.xy)<.46 && fp<.044){
      vec2 h=vec2(float(3*k+l)+id.x*37.,id.y+8.);
      vec2 T=normalize(ta.xy+tb.xy),B=vec2(-T.y,T.x);
      for(int f=0;f<4;f++){
        h+=vec2(74.,5.);
        float seed=hash(h),r=hash(h+27.);
        float hand=f<2?-1.:1.;
        vec2 q=g-mix(prev.xy,next.xy,seed);
        float span=.068+.14*r;
        float x=dot(q,T)/span;
        if(abs(x)>1.)continue;
        float y=dot(q,B)*hand-rad;
        float d=y-(.003+.085*seed*seed*seed-.115*x*x+.016*sin((3.+r*3.)*x+7.*r));
        float alpha=exp(-sq(d/max(.0018,fp*.92)*sqrt(1.+sq(1.6*x))))*(.31-.28*x*x)*min(1.,.0028/fp);
        if(alpha>lint){lint=alpha;lintZ=mix(prev.z,next.z,seed)+.07;}
      }
    }
    ta=tb;u+=du;prev=next;
   }
   a=b;b=cc;cc=d;
  }
 }
 if(hit.coverage>0.){
   vec3 L=normalize(vec3(-.72,.57,.75));
   if(uLightMode==2)L=normalize(vec3(.88,.35,.14));
   if(uLightMode==3)L=normalize(vec3(-.35,.9,-.52));
   // Broad folds tilt the diffuse and longitudinal reflection lobes.
   vec3 N=normalize(hit.normal+vec3(.21*cos(.95*g.x+.63*g.y),.14*sin(1.7*g.x-.72*g.y),0));
   vec2 vis=visibility(vec3(g,hit.z),N,L,cell);
   float sky=.22+.78*vis.y;
   float direct=max(0.,.18+.82*dot(N,L))*(.075+.925*vis.x);
   float height=.42+.58*smoothstep(-.34,.37,hit.z);
   // Counter-twisted staple fibres. Low frequencies follow the ply,
   // finer fibres wander across its crown.
   float ang=asin(hit.side);
   float run=(hit.phase-3.*ang)/29.;
   float twist=hit.phase+1.2*(noise(vec2(run*4.,ang))-.5);
   float warp=.78*ang+run*2.7+.046*sin(twist);
   vec2 st=vec2(run,warp);
   st.y+=.033*(noise(st*vec2(14,9))-.5);
   float fibres=noise(st*vec2(12,27))-.5;
   float fine=noise(st*vec2(28,56))-.5;
   float fleck=noise(st*vec2(45,110))-.5;
   float bloom=noise(st*vec2(5,8))-.5;
   float fineMask=1.-smoothstep(.006,.019,fp);
   float yarn=1.+.36*fibres+.31*fine*fineMask+.43*fleck*fineMask+.31*bloom;
   float sheen=exp(-8.*sq(dot(normalize(L+vec3(0,0,1)),hit.axis)));
   vec3 glint=vec3(.11,.088,.068)*sheen*(.18+.82*vis.x)*sky*
      (.6+fibres+fine*.65)*(.24+.76*sq(hit.side));
   float pool=.78+.29*cos(.75*g.x+.37*g.y)+.12*sin(1.63*g.y-.45*g.x);
   if(uLightMode==3)glint+=vec3(.55,.32,.16)*pow(max(0.,1.-hit.crown),1.6)*sky;
   vec3 col=film(pool*yarn*((hit.dye*vec3(.71,.565,.48)*height*
   (vec3(.22,.245,.3)*sky+direct*(.5+.5*sky))*(.78+.18*cos(twist)-.115*cos(2.*twist))+glint)));
   c=mix(c,col,hit.coverage);
 }
 if(lintZ>hit.z)c=mix(c,vec3(.91,.73,.53),lint*(uLightMode==3?1.45:.82));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
