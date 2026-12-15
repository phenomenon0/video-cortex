#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define V vec2
#define C vec3
#define S smoothstep
const float TAU=6.2831853;
float aa,t,ph,bob,lean,wind;
C sun,sky;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float mask(float d){return 1.-S(-aa,aa,d);}
float hash(V p){
 uvec2 a=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint h=a.x^a.y;h=(h^(h>>16))*2246822519u;
 return float(h^(h>>13))*2.3283064e-10;
}
float n(V p){
 V a=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(a),hash(a+V(1,0)),f.x),mix(hash(a+V(0,1)),hash(a+1.),f.x),f.y);
}
float fb(V p){return .58*n(p)+.28*n(p*2.26+41.)+.14*n(p*5.15);}
float oval(V p,V size){return (length(p/size)-1.)*min(size.x,size.y);}
float line(V p,V a,V b,float w,float e){
 V v=b-a;float f=sat(dot(p-a,v)/dot(v,v));return length(p-a-f*v)-mix(w,e,f);
}
float sm(float a,float b,float k){float h=max(k-abs(a-b),0.);return min(a,b)-h*h*.25/k;}
C marsh(V p){
 V q=p-V(3.*sin(t),0);
 float x=q.x+.11*q.y;
 float beds=fb(V(x*.013,p.y*.008))+ .25*n(V(x*.066,p.y*.006));
 float glow=exp(-sq((p.x-135.)/186.)-sq((p.y-230.)/207.));
 C c=mix(C(.006,.021,.028),C(.085,.168,.156),sq(beds))*(.55+S(130.,360.,q.y));
 c+=sun*glow*(.055+.22*sq(beds))*(1.-.75*uOpen);
 for(int i=0;i<3;i++){
 float size=58.+37.*float(i);
 V f=q/size+float(i)*27.1,id=floor(f);
 float r=hash(id);
 float d=length(fract(f)-.5-(V(hash(id+21.),hash(id+39.))-.5)*.48);
 c+=sun*(.03+glow*.32)*S(.51,1.,r)*(1.-S(.025,.24,d))*(1.-.7*uOpen);
 }
 return c;
}
// Wrap the moving surface after exactly one stride pair.
float field(V p,float period){
 V a=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 a.x=mod(a.x,period);
 V b=V(mod(a.x+1.,period),a.y);
 return mix(mix(hash(a),hash(b),f.x),mix(hash(a+V(0,1)),hash(b+V(0,1)),f.x),f.y);
}
C pool(V p,C bg){
 float depth=p.y-450.;
 float blur=S(8.,93.,abs(depth));
 V q=p-V(224.*ph,0.);
 float warp=field(q*V(7./224.,.033),7.);
 V w=q*V(5./224.,.31)+V(.48*cos(t),.4*sin(t)+warp*1.7);
 float r=.66*field(w,5.)+.34*field(w*2.,10.);
 float s=field(q*V(15./224.,.69)+r*2.,15.);
 float v=mix(s*.38+r*.62,n((p-V(7.*sin(t),0))*V(.011,.092)),blur*.9);
 v+=.09*(1.-blur)*(field(q*V(94./224.,1.51),94.)-.5);
 float light=exp(-sq((p.x-158.)/145.));
 C c=mix(C(.01,.035,.043),C(.21,.37,.41),v*v)+sun*light*(.035+.42*v*v);
 c*=1.-.74*exp(-sq((p.x-380.+80.*(v-.5))/131.)-sq(depth/32.));
 c+=sun*(.09+light*1.6)*S(.68,.89,v+.08*(s-.5));
 return mix(bg,c,S(265.,365.,p.y+7.*r));
}
// Scaled integument, with transverse plates and the narrow highlight on the tendon
void bone(inout C c,V p,V a,V b,float w,float e,float light){
 V v=b-a;float h=sat(dot(p-a,v)/dot(v,v));
 V q=p-a-h*v;
 float r=mix(w,e,h);
 float len=length(v);
 if(len>75.)r+=1.14*exp(-sq((h-.954)*17.))+.97*exp(-sq((h-.064)*15.))-.62*sin(3.14159*h);
 float d=length(q)-r;
 if(d>aa+.3)return;
 float side=dot(q,normalize(V(v.y,-v.x)))/r;
 float g=n(p*1.23),plate=fract(h*len*.53-.22*side*side+.14*g);
 float mottling=fb(V(side*2.,h*len*.07));
 C k=(sky*C(.074,.068,.063)+sun*C(.28,.176,.091)*sq(sat(.45-side*.57)))*( .38+.32*g+.18*plate+.7*mottling);
 k+=sun*.26*exp(-sq((side+.71)*7.))*g;
 k+=sky*.034*S(.48,.94,side);
 k*=1.-.22*exp(-sq((side-.19)*5.));
 c=mix(c,k*light,mask(d+.36*(g-.5)));
}
void leg(inout C c,V p,float f,float side){
 float ground=448.+side*5.;
 float swing=sat((f-.56)/.44);
 float lift=max(0.,sin(3.14159265*swing));
 if(p.x<116.||p.x>545.)return;
 float stride=112.;
 float fx=343.+stride*(2.*f-.56-2.*S(.60,.972,f));
 V root=V(337.+lean+side*10.,250.+bob),foot=V(fx,ground+2.-lift*(62.+11.*cos(swing*3.14)));
 V v=foot-root;
 float dist=length(v),h=(sq(110.)-sq(106.)+dist*dist)/2./dist;
 V joint=root+(v*h+V(v.y,-v.x)*sqrt(max(0.,sq(110.)-h*h)))/dist;
 float l=side>0.?.88:.53;
 float fold=S(.0,.34,swing)*(1.-S(.44,.90,swing));
 float surface=ground+.85*(n(V((p.x-fx)*.33,side))-.5);
 float immersion=1.-S(ground-6.,ground+1.,foot.y);
 if(p.y<230.||p.x<110.||p.x>536.)return;
 if(p.y>395.){
 float age=fract(f+.014);
 V center=V(343.+stride*(2.*age-.588)-29.,ground);
 V q=(p-center)*V(1.,5.9);
 float a=length(q)+4.*n((p-center)*V(.16,1.3)),d=a-255.*age;
 float wave=exp(-abs(d+10.)*.049-4.9*age)*S(0.,.022,age)*(1.-S(.72,.98,age));
 c*=1.-.82*exp(-sq((p.x-fx+10.)/48.)-sq((p.y-ground)/4.))*(1.-lift);
 c*=1.-.64*wave*sq(.5+.5*cos(d*.49));
 c+=sun*wave*sq(.5+.5*sin(d*.49))*(.2+.61*n(p*V(.07,.62)));
 float meniscus=abs(length((p-V(fx-2.,ground))*V(1.,6.))+2.*n((p-V(fx,ground))*.64)-11.);
 c+=sun*.42*exp(-meniscus*.65-13.*lift)*n(p*.84);
 // Droplets shed as the toes break surface
 if(swing>.02&&swing<.55){
 for(int i=0;i<6;i++){
 float j=float(i),r=hash(V(j,3.)),u=(swing-.025-r*.044)*3.75;
 V drop=V(406.+98.56*swing-7.*j+u*(8.-r*24.),ground-73.*u*(1.-u)*(r*.65+.36));
 if(u>0.&&u<1.)c+=sun*mask(oval(p-drop,V(.38+r*.51,.77+r)))*(.52+.4*r);
 }
 }
 if(p.y>surface){
 float depth=p.y-surface;
 float ripple=field(V(p.x-224.*ph,p.y)*V(11./224.,.91),11.);
 V z=V(p.x+(6.+.68*depth)*(ripple-.5),surface-depth*(.93+.33*ripple)+4.*sin(d*.49)*wave);
 float aToe=1.29*fold+.095;
 float ref=min(line(z,joint,foot,4.,4.),line(z,foot,foot+V(-49.*cos(aToe),49.*sin(aToe)),4.,2.));
 ref=max(ref,z.y-foot.y-4.-49.*sin(aToe));
 c=mix(c,C(.015,.022,.024),(.86-.5*lift)*(1.-S(-1.,3.,ref))*(1.-.84*S(.55,.74,ripple)));
 }
 }
 if(p.y>surface+.46||p.y<232.||p.x<201.||p.x>494.)return;
 C water=c;
 float shade=l*(.21+.79*S(276.,334.,p.y));
 bone(c,p,root,joint,7.8,4.25,shade);
 V thigh=mix(root,joint,.44);
 float tuft=line(p,root,thigh,18.,5.9);
 if(tuft<4.){
 float nap=fb(V((p.x-(p.y-root.y)*(joint.x-root.x)/max(joint.y-root.y,1.))*.38,p.y*.21));
 C down=mix(C(.032,.019,.018),C(.29,.126,.044),nap);
 c=mix(c,down*shade*(.61+.62*nap),mask(tuft+3.3*(nap-.5))*(1.-S(thigh.y-6.,thigh.y+5.,p.y+4.*nap)));
 }
 bone(c,p,joint,foot,4.4,3.58,l);
 V hock=joint+V(1.,.5);
 float ankle=oval(p-hock,V(5.85,7.41));
 if(ankle<3.){
 float bumps=fb((p-hock)*V(.62,.91));
 C plateColor=(sky*C(.068,.052,.041)+sun*.082*sat(.52-(p.x-hock.x)*.11))*(.35+bumps)*l;
 c=mix(c,plateColor,mask(ankle+1.7*(bumps-.5))*.86);
 }
 if(p.y<foot.y-6.)return;
 for(int i=-1;i<=2;i++){
 float j=float(i);
 float angle=1.29*fold+.105+.134*j*(1.-fold);
 float len=i==2?-23.:53.-abs(j)*12.+j*3.;
 V tip=foot+V(-len*cos(angle),min(ground+4.8-foot.y,abs(len)*sin(angle)+2.*(1.-immersion)));
 if(i==2)tip=foot+V(21.-13.*fold,4.+16.*fold);
 V mid=mix(foot,tip,.58)+V(2.*fold,-1.6-fold*3.);
 bone(c,p,foot,mid,2.65,1.85,l*.86);
 bone(c,p,mid,tip,1.93,.85,l*.85);
 bone(c,p,tip,tip+V(i==2?4.:-6.,2.6),1.,.15,l*.2);
 }
 c=mix(c,water,S(surface-1.6,surface+.45,p.y));
 c+=sun*.45*(1.-immersion)*exp(-sq((p.y-surface)*1.8)-sq((p.x-fx+4.)*.31));
}

// Curved overlapping vanes. One longitudinal coordinate drives both
// the change in cross section and the falloff of the cast shadow.
void vane(inout C c,V p,V a,V b,float radius,float bow,C pigment,float micro){
 V axis=b-a;
 float u=dot(p-a,axis)/dot(axis,axis);
 if(u<0.||u>1.05)return;
 float v=dot(p-a,normalize(V(-axis.y,axis.x)))-4.*bow*u*(1.-u);
 if(abs(v)>radius*1.6+4.)return;
 float s=v/radius;
 float rag=micro*(.21+.57*u);
 float w=sq((u-.48)*1.923)+s*s*(1.+.35*u);
 float edge=(w-1.)*(.49*radius)+rag;
 float cover=S(.085,.61,u);
 float shadow=cover*(1.-S(-.7,4.,edge-1.7*s));
 c*=1.-.184*shadow;
 if(edge>1.6)return;
 float tilt=.99-.124*s-.08*s*s+.09*S(.4,.98,u);
 float barbs=n(V(u*41.+abs(s)*8.4,s*3.));
 tilt+=.21*(barbs-.5)+.067*micro;
 tilt+=.056*exp(-abs(s+.09)*17.);
 C f=pigment*tilt+sky*.021*S(-1.9,.3,edge)*S(.34,1.,u);
 c=mix(c,f,cover*(1.-S(-.91,.97,edge)));
}
C back(V p,float m){
 float x=p.x,y=p.y;
 float z=y-205.-(x-370.)*.19;
 float l=sat(.56-.0069*z-.0014*(x-351.));
 float warm=sat(.5-.006*z-.002*(x-321.));
 float dapple=fb(p*.068);
 C light=sky*(.25+.81*l*l)+sun*(.03+.49*warm*warm);
 C base=light*C(.245,.282,.335);
 base*=.84+.23*dapple+.065*m;
 C c=base*mix(.26,.92,1.-S(29.,77.,z));
 c=mix(c,sky*C(.082,.069,.054)*(.43+dapple*.76+.31*m),S(44.,71.,z));
 if(x<252.||x>524.)return c;
 // Dark remiges lie under the slate-grey coverts.
 if(x>333.&&y>201.){
 vane(c,p,V(334,216),V(493,280),18.,10.,base*.39,m);
 vane(c,p,V(365,205),V(514,269),18.,4.,base*.52,m);
 vane(c,p,V(416,218),V(527,260),13.,-2.,base*.64,m);
 }
 // Curved tracts fan from the folded wrist, foreshortening toward the rump.
 if(y>166.&&x>283.){
 for(int i=0;i<18;i++){
 float j=float(i),u=j/17.;
 float r=hash(V(j,26.)),h=hash(V(11.,j));
 float bx=492.-9.6*j+4.*r;
 if(x>bx+7.||x<bx-87.)continue;
 V b=V(bx,254.+13.*sin(3.9*u)+8.*h-12.*u);
 V a=b-V(65.-42.*u+11.*r,44.+24.*u+12.*h);
 vane(c,p,a,b,8.+5.*r,3.+5.*h,base*(.73+.25*h),m);
 }
 for(int i=0;i<15;i++){
 float j=float(i),u=j/14.,r=hash(V(j,71.)),h=hash(V(j,37.));
 V b=V(467.-10.*j+5.*r,229.+12.*sin(u*4.)+14.*h);
 if(x<b.x-72.||x>b.x+8.)continue;
 vane(c,p,b-V(56.-37.*u+8.*h,42.+7.*r),b,8.+5.*h,2.+5.*r,base*(.81+.24*r),m);
 }
 }
 float patchD=oval(V(x-297.+.27*(y-209.),y-209.),V(17.,28.))+2.*m+6.*dapple+3.*sin(x*.29+y*.14);
 C rust=mix(C(.012,.021,.043),C(.165,.056,.02),S(197.,226.,y+8.*m));
 c=mix(c,rust*(.53+.7*dapple),.83*(1.-S(-6.,5.,patchD)));
 if(x<346.&&y>176.){
 vane(c,p,V(269,191),V(310,227),8.,2.,base*.58,m);
 vane(c,p,V(274,182),V(312,213),7.,-2.,base*.67,m);
 vane(c,p,V(267,182),V(302,204),8.,-3.,base*.86,m);
 }
 if(y<255.){
 // Broad mantle planes with separate lay, length and curl.
 C k=base*(1.02+.11*dapple);
 vane(c,p,V(346,166),V(502,247),15.,-10.,k*.68,m);
 vane(c,p,V(343,167),V(472,236),16.,-5.,k*.81,m);
 vane(c,p,V(329,168),V(427,226),15.,-5.,k*.86,m);
 vane(c,p,V(308,170),V(392,216),14.,-7.,k*.92,m);
 vane(c,p,V(286,173),V(335,219),12.,-4.,k*.92,m);
 vane(c,p,V(316,151),V(481,223),19.,-16.,k*.96,m);
 vane(c,p,V(303,150),V(436,207),16.,-8.,k,m);
 vane(c,p,V(280,158),V(382,202),14.,-8.,k*1.04,m);
 vane(c,p,V(296,145),V(414,181),20.,-4.,k*1.02,m);
 vane(c,p,V(276,168),V(351,193),13.,-9.,k*.96,m);
 if(x<390.&&y<211.){
 vane(c,p,V(265,180),V(314,197),10.,-4.,k*.88,m);
 vane(c,p,V(274,169),V(331,186),10.,-6.,k*1.12,m);
 vane(c,p,V(287,165),V(358,178),12.,-7.,k*.95,m);
 vane(c,p,V(301,151),V(379,171),10.,-5.,k*1.07,m);
 }
 }
 return c;
}
V skull;
void arc(V p,V a,V b,V g,float wa,float wb,float wc,float start,inout V res){
 V m=a;float w=wa;
 for(int i=1;i<=8;i++){
 float f=float(i)*.125;
 V z=mix(mix(a,b,f),mix(b,g,f),f);
 float r=mix(mix(wa,wb,f),mix(wb,wc,f),f);
 V v=z-m;float h=sat(dot(p-m,v)/dot(v,v));
 float d=length(p-m-v*h)-mix(w,r,h);
 if(d<res.x)res=V(d,start+f+(h-1.)*.125);
 m=z;w=r;
 }
}
void bird(inout C c,V p){
 V q=p-skull;
 float pitch=.234+.027*sin(t*2.);
 q.y+=q.x*pitch;
 if(p.x<49.||p.x>567.||p.y<43.||p.y>310.||(p.x>290.&&p.y<126.)||(p.x<149.&&abs(q.y)>22.)||(p.x<165.&&p.y>225.))return;
 float x=p.x-365.;
 float y=p.y-211.-.215*x;
 float m=(n(p*.67)-.5)*1.42+.49*(n(p*1.41)-.5);
 // Primaries overlap the tail below the folded wing.
 if(x>40.&&p.y>207.){
 for(int i=0;i<6;i++){
 float j=float(i),r=hash(V(j,45.));
 float z=p.y-223.-j*7.-(x-63.)*(.455-.047*j);
 float d=oval(V(x-102.+j*3.,z),V(82.+7.*r,11.+r*3.));
 C k=sky*C(.026,.032,.052)*(.47+.68*r-.022*z+.15*m);
 k+=sun*.028*exp(-abs(z+7.)*.53);
 c=mix(c,k,mask(d+m*.69));
 }
 }
 float body=oval(V(x+7.,y),V(x<0.?109.:170.,69.-.153*max(x,0.)));
 float chest=oval(V(x+39.,p.y-222.-x*.21),V(98.,60.));
 float rump=oval(V(x-15.,p.y-232.-x*.133),V(110.,44.));
 body=sm(sm(body,chest,15.),rump,16.);
 V curve=V(400.,0.);
 if(p.x>145.&&p.x<335.&&p.y<274.){
 V a=skull+V(24.,2.),b=V(216.+wind*.55,135.),g=V(199.+wind*.25,197.);
 arc(p,a,skull+V(84.,35.),b,20.,14.,18.,0.,curve);
 arc(p,b,V(159.+wind*.3,154.),g,18.,17.,26.,1.,curve);
 arc(p,g,V(239.,231.),V(294.,227.),26.,29.,40.,2.,curve);
 }
 float cranium=sm(oval(q-V(14,1),V(36.,20.)),oval(q-V(-7,4),V(26.,14.)),9.);
 float neck=sm(curve.x,cranium,12.);
 float d=sm(neck,body,3.+15.*S(173.,209.,p.y));
 float throatMix=S(-16.,23.,body-neck);
 float faceMix=S(-16.,18.,curve.x-cranium+16.*(1.-S(-4.,5.,q.y)));
 float breast=S(178.,240.,p.y)*(1.-S(247.,317.,p.x));
 float ruffle=n(V(p.x-.51*p.y,p.y)*V(.28,.063));
 d+=m*.59+(ruffle-.49)*(.63+5.*breast+.75*S(247.,278.,p.y));
 // Short occipital crest.
 if(q.x>23.&&q.x<78.&&abs(q.y)<23.){
 float u=(q.x-23.)/55.;
 float z=q.y+10.-u*(21.+sin(t)*1.5)+3.*sin(4.*u);
 c=mix(c,sky*C(.019,.024,.034),mask(abs(z+m*.43)-6.*sq(1.-u))*(1.-S(.68,.97,u)));
 }
 if(d<aa+1.){
 C k=C(0.);
 if(throatMix<1.)k=back(p,m);
 float rim=sat(.41-.011*y-.002*x);
 if(throatMix>0.){
 
 float lower=S(117.,156.,p.y);
 float center=mix(245.+wind,188.+wind*.25+1.17*max(p.y-185.,0.),lower);
 float side=sat(.5+(p.x-center)*.018);
 float l=1.-side;
 float down=fb(V(.238*(p.x-.73*max(p.y-181.,0.)),p.y*.089));
 float contour=n(V(.58*(p.x-.87*max(p.y-186.,0.)),p.y*.21));
 float fluff=.68+.41*down+.116*m+.21*contour;
 float front=S(130.,151.,p.y)*(1.-S(.11,.45,side+.14*(down-.54)));
 C neckColor=mix(sky*C(.127,.099,.089),sun*C(.49,.44,.413),l*l);
 neckColor+=sky*C(.066,.052,.048)*S(-2.,18.,-d);
 neckColor*=1.-.64*exp(-sq((p.y-117.)/18.)-sq((p.x-219.)/21.));
 float spots=fb(V((d+down*2.)*.36,(p.y+.37*p.x)*.076));
 neckColor=mix(neckColor,mix(C(.65,.59,.49),C(.035,.028,.026),S(.47,.66,spots)),front*.88);
 neckColor*=fluff*(1.-.43*S(211.,267.,p.y));
 neckColor*=1.-.33*exp(-sq((p.y-skull.y-24.)/13.)-sq((p.x-skull.x-27.)/25.));
 neckColor+=sun*.13*breast*S(.43,.8,down)*S(194.,237.,p.y);
 neckColor=mix(neckColor,sky*C(.14,.155,.17)*fluff,S(234.,302.,p.x)*S(156.,203.,p.y));
 // Broad short contour feathers on the lower breast
 if(p.y>181.&&p.x<306.){
 for(int i=0;i<11;i++){
 float j=float(i),r=hash(V(j,85.)),h=hash(V(j,17.));
 V a=V(187.+j*6.+5.*r,181.+11.*h);
 V b=a+V(39.+23.*h,51.+23.*r);
 vane(neckColor,p,a,b,6.+4.*h,6.*r,neckColor*(.57+.91*r),m);
 }
 }
 if(faceMix>0.){
 float f=fb(q*V(.27,.49));
 float cap=q.y-.4+.003*sq(q.x-20.)+1.65*m+1.2*f;
 C face=mix(C(.57,.51,.41),sky*C(.21,.187,.16),S(2.,18.,q.y));
 face=mix(face,sky*C(.018,.024,.041), (1.-S(-1.5,1.7,cap))*S(-17.,6.,q.x));
 face=mix(face,C(.71,.7,.64),1.-S(-1.,1.,q.y+8.+.014*sq(q.x-5.)+1.8*m));
 face*=.75+.46*f+.12*m;
 face*=1.-.32*S(3.,20.,q.y);
 neckColor=mix(neckColor,face,faceMix);
 l=mix(l,sat(.39-.034*q.y-.015*q.x),faceMix);
 }
 k=mix(k,neckColor,throatMix);
 rim=mix(rim,l,throatMix);
 }
 k+=sun*(uLightMode>=2?1.8:.84)*sq(rim)*exp(min(0.,d*.37))*(.83+.26*m);
 k+=sky*.018*exp(-abs(d)*.17)*(1.-rim);
 c=mix(c,k,1.-S(-aa-.32,aa+.32,d));
 }
 if(q.x>11.||abs(q.y)>22.)return;
 float u=sat((q.x+136.)/120.);
 float seam=3.+3.7*u*u;
 float h=q.y-seam;
 float bill=max(max(-q.x-136.,q.x+6.+h*.75),max(-h-u*12.,h-u*(11.-4.*u)));
 float fib=fb(q*V(.09,.93));
 C beak=mix(C(.69,.265,.038),C(.082,.075,.061),S(.17,.88,u));
 beak=mix(beak,mix(C(.83,.36,.057),C(.39,.245,.096),S(.6,1.,u)),S(-.2,2.,h));
 beak*=.66+.57*fib;
 beak+=sun*.24*exp(-abs(h+u*10.9)*.75);
 beak*=1.-.87*mask(abs(h)-.55);
 beak*=1.-.82*mask(oval(V(q.x+36.,h+4.),V(6.,1.)));
 c=mix(c,beak,mask(bill)*(1.-S(-31.,-7.,q.x+fib*7.)*S(1.,5.,h)));
 float lore=oval(q+V(12.,-.8),V(21.,6.));
 c=mix(c,mix(C(.022,.031,.033),C(.33,.26,.103),S(-4.,7.,q.y))*(.57+.58*fib),1.-S(-2.,2.,lore+m));
 V eye=V(q.x,q.y-pitch*q.x);
 float r=length(eye);
 c*=1.-.79*exp(-.014*sq(r));
 float blink=1.-S(0.,.12,abs(t-4.87));
 float lid=abs(eye.y+.39+.13*eye.x)-3.66+4.4*blink+.087*sq(eye.x);
 c+=sky*C(.23,.17,.103)*exp(-sq((lid-1.1)*1.45))*S(.4,3.,eye.y);
 C iris=C(.48,.303,.094)*(.47+.58*fib+.12*eye.y);
 C ball=mix(C(.014,.013,.014),iris,mask(r-3.83));
 ball=mix(ball,C(.005,.008,.009),mask(r-2.26));
 ball*=.28+.72*S(-3.,1.,eye.y);
 ball+=C(.18,.25,.29)*mask(oval(eye+V(.6,1.4),V(1.9,.64)))+C(1.35)*mask(length(eye+V(1.45,1.37))-.57);
 c=mix(c,ball,mask(lid));
}

C aces(C x){return (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);}
void main(){
 ph=fract(uTime/3.);t=TAU*ph;
 float zoom=uCamMode==1?2.5:1.;
 aa=350./uResolution.y/zoom;
 V p=(gl_FragCoord.xy/uResolution-.5)*V(680.,-510.)/zoom+(uCamMode==1?V(175,119):V(310,255));
 sun=uLightMode==3?C(1.7,.66,.23):uLightMode==2?C(1.5,.85,.46):C(1.,.696,.39);
 sky=C(.68,.84,1.)*(uLightMode==3?.33:uLightMode==2?.58:1.);
 sun=mix(sun,C(.42,.69,.93),uOpen);
 bob=5.*cos(2.*t-.8)+1.2*sin(t);
 lean=7.*sin(2.*t+.14);
 wind=10.*sin(t*2.-.61);
 skull=V(201.+wind,84.-bob*.79);
 C c=p.y<366.?marsh(p):C(0.);
 if(p.y>256.)c=pool(p,c);
 if(p.y>232.){leg(c,p,fract(ph+.52),-1.);
 leg(c,p,fract(ph+.02),1.);}
 V q=p-V(lean,bob);
 bird(c,q);
 c*=1.-.35*dot(gl_FragCoord.xy/uResolution-.5,gl_FragCoord.xy/uResolution-.5);
 c=pow(clamp(aces(max(c,C(.002))),.0,1.),C(.45455));
 if(uLightMode==1)c=C(dot(c,C(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
